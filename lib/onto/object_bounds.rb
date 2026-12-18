# frozen_string_literal: true

module Onto
  # 同じ上位プロパティの値が最大一つなら、別々の存在条件も同じ対象で満たす。
  module ObjectBounds
    Filler = Axioms::Filler
    module_function

    def functional(schema, name)
      spec = schema.property!(name)
      return [:functional, name] if spec.functional

      inverse = schema.inverses[name]
      return [:inverse_functional, inverse] if inverse && schema.property!(inverse).inverse_functional
      return [:inverse_functional, name] if spec.symmetric && spec.inverse_functional

      nil
    end

    def incompatible_pair(schema, taxonomy, rules)
      needs = rules.select { |r| Filler.counted?(r) && Filler.minimum(r).positive? && Filler.scope(r) }
      return if needs.size < 2

      needs.combination(2) do |a, b|
        common = schema.super_properties_of(a.prop) & schema.super_properties_of(b.prop)
        common.each do |prop|
          limit = functional(schema, prop) || rules.find do |rule|
            rule.is_a?(Axioms::Cardinality) && rule.prop == prop && !rule.qualifier && Filler.maximum(rule) == 1
          end
          next unless limit && Filler.disjoint?(taxonomy, Filler.scope(a), Filler.scope(b))

          return [a, b, prop, limit]
        end
      end
      nil
    end

    def describe(a, b, prop)
      ":#{prop} の値は最大 1 個ですが、#{Filler.describe(a.schema_key)}と#{Filler.describe(b.schema_key)}で排他的な型が必要です。"
    end
  end
end
