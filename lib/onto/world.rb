# frozen_string_literal: true

module Onto
  class World
    attr_reader :schema

    def initialize(schema)
      @schema, @records = schema, {}
    end

    def individual(id, type:)
      rec = Record.new(id: id, schema: @schema, asserted_types: type)
      yield rec if block_given?
      @records[id] = rec
    end

    def [](id)
      @records.fetch(id)
    end

    def reason
      Reasoner.new(@schema, @records.transform_values(&:dup_frozen).freeze).run
    end
  end
end
