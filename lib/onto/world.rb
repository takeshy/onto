# frozen_string_literal: true

module Onto
  class World
    attr_reader :schema

    def initialize(schema)
      @schema, @records = schema, {}
      @different_pairs = Set.new.freeze
    end

    def individual(id, type: [])
      rec = Record.new(id: id, schema: @schema, asserted_types: type)
      yield rec if block_given?
      @records[id] = rec
    end

    def [](id)
      @records.fetch(id)
    end

    def assert_different!(left, right)
      pair = different_pair(left, right)
      @different_pairs = (@different_pairs | [pair]).freeze
    end

    def retract_different!(left, right)
      @different_pairs = (@different_pairs - [different_pair(left, right)]).freeze
    end

    def reason
      Reasoner.new(@schema, @records.transform_values(&:dup_frozen).freeze, @different_pairs).run
    end

    def save(path)
      Storage.save(path, @schema, @records, @different_pairs)
    end

    private

    def different_pair(left, right)
      pair = [Onto.name!(left), Onto.name!(right)].sort.freeze
      raise ArgumentError, "同じ ID :#{left} の相異性は明示できません" if left == right

      pair
    end
  end
end
