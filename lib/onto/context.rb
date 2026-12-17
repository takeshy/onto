# frozen_string_literal: true

module Onto
  # 推論中と確定後で同じ問い合わせを使う。
  class Context
    attr_reader :schema, :records, :types_map, :different_pairs

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze)
      @schema, @records, @types_map = schema, records, types_map
      @different_pairs = different_pairs
    end

    def instance_of?(id, concept = nil)
      return super(id) if concept.nil? # 1 引数なら Ruby 本来の型検査

      @types_map.fetch(id).include?(concept)
    end

    def disjoint_from?(id, concept)
      @types_map.fetch(id).any? { |t| @schema.concepts_disjoint?(t, concept) }
    end

    def different?(left, right)
      return false if left == right
      return true if @different_pairs.include?([left, right].sort)

      left_types, right_types = @types_map[left], @types_map[right]
      return false unless left_types && right_types

      @schema.disjoint_pairs.any? do |a, b|
        (left_types.include?(a) && right_types.include?(b)) || (left_types.include?(b) && right_types.include?(a))
      end
    end
  end
end
