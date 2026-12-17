# frozen_string_literal: true

module Onto
  # 推論中と確定後で同じ問い合わせを使う。
  class Context
    attr_reader :schema, :records, :types_map, :different_pairs

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze, relations: nil)
      @schema, @records, @types_map = schema, records, types_map
      @different_pairs = different_pairs
      @relations = relations || Relations.new(schema, records)
    end

    def property_value(id, prop)
      @relations.value(@records.fetch(id), prop)
    end

    def inferred_properties(id)
      @relations.inferred(id)
    end

    def relation_evidence(id, prop, value)
      @schema.object_property!(prop)
      record = @records.fetch(id)
      proof = @relations.proof(id, prop, value)
      return proof if proof
      return unless Array(record.props[prop]).include?(value)

      Evidence.new(:value, id, prop, value)
    end

    def instance_of?(id, concept = nil)
      return super(id) if concept.nil? # 1 引数なら Ruby 本来の型検査

      @types_map.fetch(id).include?(concept)
    end

    def disjoint_from?(id, concept)
      !disjoint_pair(@types_map.fetch(id), @schema.ancestors_of(concept)).nil?
    end

    def different?(left, right)
      return false if left == right
      return true if @different_pairs.include?([left, right].sort)

      left_types, right_types = @types_map[left], @types_map[right]
      return false unless left_types && right_types

      !disjoint_pair(left_types, right_types).nil?
    end

    private

    # 型集合は祖先を含む。宣言された排他ペアを引数に対応する向きで返す。
    def disjoint_pair(left_types, right_types)
      @schema.disjoint_pairs.each do |a, b|
        return [a, b] if left_types.include?(a) && right_types.include?(b)
        return [b, a] if left_types.include?(b) && right_types.include?(a)
      end
      nil
    end
  end
end
