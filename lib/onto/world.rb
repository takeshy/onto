# frozen_string_literal: true

module Onto
  class World
    attr_reader :schema, :asserted_identity_pairs

    def initialize(schema, source: nil)
      unless source.nil? || (source.is_a?(Snapshot) && source.schema.equal?(schema))
        raise ArgumentError, "同じスキーマの Snapshot が必要です"
      end

      @schema = schema
      # Snapshot の Record が持つ明示した事実だけを編集可能なコピーに戻す。
      @records = source ? source.records.transform_values(&:dup) : {}
      @different_pairs = source ? source.different_pairs : Set.new.freeze
      @asserted_identity_pairs = source ? source.asserted_identity_pairs : Set.new.freeze
    end

    def individual(id, type: [])
      rec = Record.new(id: id, schema: @schema, asserted_types: type)
      yield rec if block_given?
      @records[id] = rec
    end

    def [](id)
      @records.fetch(id)
    end

    def assert_not_type!(id, name)
      self[id].assert_not_type!(name)
    end

    def retract_not_type!(id, name)
      self[id].retract_not_type!(name)
    end

    def assert_not!(id, prop, value)
      self[id].assert_not!(prop, value)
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

    def reason(strict_methods: false)
      raise ArgumentError, "strict_methods は真偽値で指定してください" unless [true, false].include?(strict_methods)

      snapshot = Reasoner.new(@schema, @records.transform_values(&:dup_frozen).freeze, @different_pairs,
                              asserted_identity_pairs: @asserted_identity_pairs).run
      strict_methods ? snapshot.check_method_conflicts! : snapshot
    end

    def what_if(&edit)
      raise ArgumentError, "what_if に編集ブロックが必要です" unless edit

      reason.what_if(&edit)
    end

    def save(path)
      Storage.save(path, @schema, @records, @different_pairs, @asserted_identity_pairs)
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

    private

    def initialize_copy(other)
      super
      # Record の値、閉鎖状態、相異性と同一性は凍結済みで、編集時に差し替えられる。
      @records = @records.transform_values(&:dup)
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
