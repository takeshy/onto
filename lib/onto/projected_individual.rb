# frozen_string_literal: true

module Onto
  class ProjectedIndividual
    attr_reader :id, :asserted_types, :inferred_types, :all_types

    def initialize(record, snapshot)
      @id = record.id
      @record, @snapshot = record, snapshot
      @asserted_types = record.asserted_types.to_a.freeze
      @all_types = snapshot.types_map.fetch(@id).to_a.freeze
      @inferred_types = (@all_types - @asserted_types).freeze
      @all_types.each { |t| extend(snapshot.schema.concepts.fetch(t).mod) }
      freeze
    end
  end
end
