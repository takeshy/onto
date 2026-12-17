# frozen_string_literal: true

module Onto
  # 推論中と確定後で同じ問い合わせを使う。
  class Context
    attr_reader :schema, :records, :types_map

    def initialize(schema, records, types_map)
      @schema, @records, @types_map = schema, records, types_map
    end

    def instance_of?(id, concept = nil)
      return super(id) if concept.nil? # 1 引数なら Ruby 本来の型検査

      @types_map.fetch(id).include?(concept)
    end

    def disjoint_from?(id, concept)
      @types_map.fetch(id).any? { |t| @schema.concepts_disjoint?(t, concept) }
    end
  end
end
