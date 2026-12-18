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

    # 互いに排他的な条件だけを合算する。重なる枝を選んでも別の組を試す。
    def disjoint_minima(taxonomy, rules, prop, minimum, qualifier = nil)
      return if minimum < 2 || rules.size < 2

      strongest = {}
      rules.each do |rule|
        next unless Filler.counted?(rule) && Filler.minimum(rule).positive?
        # 単独で閾値に届く条件は、複数の条件からの証明を隠さないよう除く。
        next if Filler.minimum(rule) >= minimum

        scope = Filler.scope(rule)
        next unless scope && taxonomy.super_properties_of(rule.prop).include?(prop)
        next unless Filler.covers?(taxonomy, qualifier, scope)

        key = Filler.key(scope)
        old = strongest[key]
        strongest[key] = rule unless old && Filler.minimum(old) >= Filler.minimum(rule)
      end
      return if strongest.size < 2

      choices = strongest.values.sort_by { |r| -Filler.minimum(r) }
      pending = [[[], choices, minimum]]
      until pending.empty?
        selected, candidates, needed = pending.pop
        total = candidates.sum { |r| Filler.minimum(r) }
        next if total < needed

        first, *rest = candidates
        count = Filler.minimum(first)
        pending << [selected, rest, needed] if total - count >= needed
        if count >= needed
          # 上限を満たす組は複数あり得る。全称条件を導く場合は全ての組を調べる。
          return selected + [first] unless block_given?

          yield selected + [first]
          next
        end

        compatible = rest.select { |r| Filler.disjoint?(taxonomy, Filler.scope(first), Filler.scope(r)) }
        pending << [selected + [first], compatible, needed - count] unless compatible.empty?
      end
      nil
    end

    def describe_minima(prop, rules)
      parts = rules.map { |r| Filler.describe(r.schema_key) }
      "対象が互いに排他的な#{parts.join('、')}から :#{prop} は最低 #{rules.sum { |r| Filler.minimum(r) }} 個必要です。"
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
