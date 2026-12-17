# frozen_string_literal: true

module Onto
  class StaleWorldError < StandardError
    attr_reader :input_diff

    def initialize(message = nil, input_diff: nil)
      @input_diff = input_diff
      super(message)
    end
  end

  TransactionResult = Data.define(:snapshot, :violations, :error) do
    def committed? = !snapshot.nil?
    def stale? = error.is_a?(StaleWorldError)
    def input_diff = stale? ? error.input_diff : nil
    def conflicts = error.is_a?(InconsistencyError) ? error.conflicts : [].freeze
    def method_conflicts = error.is_a?(MethodConflictError) ? error.conflicts : {}.freeze
  end

  class World
    attr_reader :schema, :asserted_identity_pairs

    def initialize(schema, source: nil)
      unless source.nil? || (source.is_a?(Snapshot) && source.schema.equal?(schema))
        raise ArgumentError, "同じスキーマの Snapshot が必要です"
      end

      @schema = schema
      restore(source)
    end

    def sources = @sources.dup.freeze

    def source(id, name:, url: nil)
      Onto.name!(id)
      raise ArgumentError, "出典の重複 :#{id}" if @sources.key?(id)

      @sources[id] = { name: Annotation.text(name), url: url.nil? ? nil : Annotation.text(url) }.freeze
    end

    def retract_source!(id)
      @sources.fetch(id)
      @records.each_value { |record| record.retract_source!(id) unless record.fact_sources.empty? }
      @sources.delete(id)
      self
    end

    def individual(id, type: [])
      rec = Record.new(id: id, schema: @schema, asserted_types: type, registry: @sources)
      yield rec if block_given?
      @records[id] = rec
    end

    def [](id)
      @records.fetch(id)
    end

    def assert_not_type!(id, name, source: nil)
      self[id].assert_not_type!(name, source: source)
    end

    def retract_not_type!(id, name)
      self[id].retract_not_type!(name)
    end

    def assert_not!(id, prop, value, source: nil)
      self[id].assert_not!(prop, value, source: source)
    end

    def retract_not!(id, prop, value)
      self[id].retract_not!(prop, value)
    end

    def assert_different!(left, right)
      pair = different_pair(left, right)
      @different_pairs = (@different_pairs | [pair]).freeze
    end

    def retract_different!(left, right)
      @different_pairs = (@different_pairs - [different_pair(left, right)]).freeze
    end

    def assert_same!(left, right)
      @asserted_identity_pairs = (@asserted_identity_pairs | [id_pair(left, right)]).freeze
    end

    def retract_same!(left, right)
      @asserted_identity_pairs = (@asserted_identity_pairs - [id_pair(left, right)]).freeze
    end

    def reason(strict_methods: false, previous: nil)
      raise ArgumentError, "strict_methods は真偽値で指定してください" unless [true, false].include?(strict_methods)

      registry = sources
      records = @records.transform_values { |r| r.dup_frozen(registry) }.freeze
      unless previous.nil?
        snapshot = Incremental.new(previous, @schema, records, @different_pairs, @asserted_identity_pairs, registry).run
      end
      snapshot ||= Reasoner.new(@schema, records, @different_pairs, sources: registry,
                               asserted_identity_pairs: @asserted_identity_pairs).run
      strict_methods ? snapshot.check_method_conflicts! : snapshot
    end

    # 不整合で reason できない World も比較できる。推論結果は使わない。
    def same_facts?(other)
      other.is_a?(World) && @schema.equal?(other.schema) &&
        @sources == other.sources && @different_pairs == other.different_pairs &&
        @asserted_identity_pairs == other.asserted_identity_pairs &&
        @records.keys == other.records.keys &&
        @records.all? { |id, record| Record.same_facts?(record, other[id]) }
    end

    def fact_diff(other)
      unless other.is_a?(World) && @schema.equal?(other.schema)
        raise ArgumentError, "同じスキーマの World が必要です"
      end

      FactDiff.new(records: [@records, other.records], sources: [@sources, other.sources],
                   different_pairs: [@different_pairs, other.different_pairs],
                   identity_pairs: [@asserted_identity_pairs, other.asserted_identity_pairs])
    end

    def transaction(validate: nil, strict_methods: false)
      raise ArgumentError, "transaction に編集ブロックが必要です" unless block_given?
      raise ArgumentError, "同じ World の transaction は入れ子にできません" if @editing
      raise ArgumentError, "strict_methods は真偽値で指定してください" unless [true, false].include?(strict_methods)

      profiles = Validation.profiles(@schema, validate)
      original = dup
      draft = original.dup
      @editing = true
      begin
        yield draft
        commit_draft(draft, profiles, strict_methods, original)
      ensure
        @editing = false
      end
    end

    def repairs(**options)
      Repairs.new(self, @records, @different_pairs, **options)
    end

    def what_if(&edit)
      raise ArgumentError, "what_if に編集ブロックが必要です" unless edit

      reason.what_if(&edit)
    end

    def save(path)
      Storage.save(path, @schema, @records, @different_pairs, @asserted_identity_pairs, @sources)
    end

    # 不整合で Snapshot を作れない場合も、同じ入力を外部推論器に渡せる。
    def to_turtle
      facts = Exporters::Turtle.facts(@schema, @records, @different_pairs, @asserted_identity_pairs)
      [@schema.to_turtle, facts].join("\n\n")
    end

    # 語の置換は明示的に依頼されたときだけ行い、比較用に元の World を残す。
    def with_term_replacements
      copy = dup
      @records.each do |id, record|
        record.negative_assertions.each do |prop, value|
          vocabulary = @schema.property!(prop).vocabulary
          next unless vocabulary

          replacement = @schema.vocabulary(vocabulary).replacements[value]
          next unless replacement

          copy[id].retract_not!(prop, value)
          copy[id].assert_not!(prop, replacement.name)
        end
        record.props.each do |prop, raw|
          next if raw.nil?

          vocabulary = @schema.property!(prop).vocabulary
          next unless vocabulary

          replacements = @schema.vocabulary(vocabulary).replacements
          next if replacements.empty?

          values = Array(raw).map { |name| replacements[name]&.name || name }
          value = raw.is_a?(Array) ? values : values.first
          copy[id].public_send("#{prop}=", value) unless value == raw
        end
      end
      copy
    end

    protected

    attr_reader :records, :different_pairs

    private

    def commit_draft(draft, profiles, strict_methods, original)
      candidate = draft.reason(strict_methods: strict_methods)
      violations = Validation.violations(profiles, candidate)
      return TransactionResult.new(nil, violations, nil) unless violations.empty?
      unless same_facts?(original)
        error = StaleWorldError.new("編集中に元の World が変更されました", input_diff: original.fact_diff(self))
        return TransactionResult.new(nil, [].freeze, error)
      end

      restore(candidate)
      TransactionResult.new(candidate, violations, nil)
    rescue InconsistencyError, ProjectionError, MethodConflictError => e
      TransactionResult.new(nil, [].freeze, e)
    end

    # 投影結果やブロックに渡した編集用 Record を保持しない。
    def restore(source)
      registry = source ? source.sources.dup : {}
      records = source ? source.records.transform_values { |r| r.copy_with_sources(registry) } : {}
      @sources, @records = registry, records
      @different_pairs = source ? source.different_pairs : Set.new.freeze
      @asserted_identity_pairs = source ? source.asserted_identity_pairs : Set.new.freeze
    end

    def initialize_copy(other)
      super
      @editing = false
      # Record の値、閉鎖状態、相異性と同一性は凍結済みで、編集時に差し替えられる。
      @sources = @sources.dup
      @records = @records.transform_values { |r| r.copy_with_sources(@sources) }
    end

    def id_pair(left, right)
      [Onto.name!(left), Onto.name!(right)].sort.freeze
    end

    def different_pair(left, right)
      pair = id_pair(left, right)
      raise ArgumentError, "同じ ID :#{left} の相異性は明示できません" if left == right

      pair
    end
  end
end
