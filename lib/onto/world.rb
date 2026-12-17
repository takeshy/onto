# frozen_string_literal: true

module Onto
  class World
    attr_reader :schema, :asserted_identity_pairs

    def initialize(schema)
      @schema, @records = schema, {}
      @different_pairs = Set.new.freeze
      @asserted_identity_pairs = Set.new.freeze
    end

    def individual(id, type: [])
      rec = Record.new(id: id, schema: @schema, asserted_types: type)
      yield rec if block_given?
      @records[id] = rec
    end

    def [](id)
      @records.fetch(id)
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

    def reason
      Reasoner.new(@schema, @records.transform_values(&:dup_frozen).freeze, @different_pairs,
                   asserted_identity_pairs: @asserted_identity_pairs).run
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
