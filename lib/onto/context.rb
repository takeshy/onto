# frozen_string_literal: true

module Onto
  # 推論中と確定後で同じ問い合わせを使う。
  class Context
    include Distinctness

    attr_reader :schema, :records, :types_map, :different_pairs

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze, relations: nil, exclusions: {}.freeze)
      @schema, @records, @types_map = schema, records, types_map
      @different_pairs = different_pairs
      @exclusions = exclusions
      @relations = relations || Relations.new(schema, records)
      @universal_rules = {}
      schema.concepts.each do |type, meta|
        rules = meta.axioms.grep(Axioms::Universal)
        @universal_rules[type] = rules.freeze unless rules.empty?
      end
      @universal_rules.freeze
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
      ancestors = @schema.ancestors_of(concept)
      !disjoint_pair(@types_map.fetch(id), ancestors).nil? || !excluded_type(id, ancestors).nil?
    end

    def exclusion_evidence(id, forbidden)
      actual, excluded = disjoint_pair(@types_map.fetch(id), @schema.ancestors_of(forbidden))
      return exclusion_proof(id, forbidden) unless actual

      Evidence.new(:disjoint, actual, :disjoint_with, excluded, [evidence(id, actual)])
    end

    def exclusion_proof(id, concept)
      type = excluded_type(id, @schema.ancestors_of(concept))
      return unless type

      proof = @exclusions.fetch(id).fetch(type)
      type == concept ? proof : Evidence.new(:excluded_subclass, id, :not_a, concept, [proof])
    end

    private

    def excluded_type(id, types)
      exclusions = @exclusions[id]
      types.find { |type| exclusions.key?(type) } if exclusions
    end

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
