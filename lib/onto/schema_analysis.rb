# frozen_string_literal: true

module Onto
  # 個体や Ruby のフックを実行せず、必要条件だけで空と証明できる概念を探す。
  class SchemaAnalysis
    Filler = Axioms::Filler

    def initialize(schema, taxonomy)
      @schema = schema
      @taxonomy = taxonomy
      @reasons = {}
      @alternatives = []
      dependents = Hash.new { |h, k| h[k] = [] }
      schema.concepts.each_key do |name|
        ancestors = taxonomy.ancestors_of(name)
        rules = taxonomy.requirements(name).to_a
        reason = contradiction(name, ancestors, rules)
        @reasons[name] = reason.freeze if reason
        rules.each do |rule|
          if rule.is_a?(Axioms::UnionOf) && rule.names.all?(Symbol)
            @alternatives << [name, rule.names]
          end
          next unless Filler.counted?(rule) && Filler.minimum(rule).positive?

          target = Filler.scope(rule)
          dependents[target] << [name, rule.prop] if target.is_a?(Symbol)
        end
      end
      propagate_empty(dependents)
      @reasons.freeze
      freeze
    end

    def names = @reasons.keys.sort.freeze

    def explain(name)
      @schema.ancestors_of(name)
      @reasons[name]
    end

    # 同じ個体に両方の必要条件を課す。存在条件ごとに異なる値を許す点も単独の検査と同じ。
    def joint_conflict(a, b)
      left = @taxonomy.ancestors_of(a)
      right = @taxonomy.ancestors_of(b)
      ancestors = left | right
      rules = (@taxonomy.requirements(a) | @taxonomy.requirements(b)).to_a
      contradiction(a, ancestors, rules) || incompatible_expression(b, rules)
    end

    private

    def propagate_empty(dependents)
      queue = @reasons.keys
      loop do
        queue.each do |empty|
          dependents[empty].each do |name, prop|
            next if @reasons.key?(name)

            @reasons[name] = ":#{prop} に所属不能な :#{empty} の個体が必要です。".freeze
            queue << name
          end
        end
        queue.clear
        @alternatives.each do |name, options|
          next if @reasons.key?(name)
          next unless options.all? { |type| @reasons.key?(type) || @taxonomy.concepts_disjoint?(name, type) }

          @reasons[name] = ":#{name} は和集合のどの候補にも所属できません（#{options.join('、')}）。".freeze
          queue << name
        end
        break if queue.empty?
      end
    end

    # 全称条件だけなら値を持たない個体も許される。存在条件ごとに別の値を許す。
    def data_contradiction(rules)
      rules.group_by(&:prop).each do |prop, group|
        spec = @schema.property!(prop)
        next unless spec.literal?

        limits = DataBounds.for_rules(spec, group)
        if limits.upper && limits.lower > limits.upper
          return ":#{prop} の異なる値の下限 #{limits.lower} 個が上限 #{limits.upper} 個を超えます。"
        end
        all, some = group.grep(Axioms::DataValuesFrom).partition { |rule| !rule.some? }
        all += some if limits.upper == 1
        next if all.empty?

        bounds = all.map { |rule| rule.range.interval }.reduce(&:intersect)
        impossible = some.find { |rule| bounds.intersect(rule.range.interval).empty? }
        impossible ||= group.grep(Axioms::HasValue).find do |rule|
          rule.candidates.none? { |v| all.all? { |r| r.range.include?(v) } }
        end
        next unless impossible

        details = (all + [impossible]).map { |rule| Filler.describe(rule.schema_key) }.uniq
        limit = if spec.functional
                  "functional により値は最大 1 個です。"
                elsif limits.upper == 1
                  "値は最大 1 個です。"
                end
        return ":#{prop} の範囲が両立しません。#{limit}#{details.join('、')}"
      end
      nil
    end

    def incompatible_expression(name, rules)
      rules.each do |rule|
        if rule.is_a?(Axioms::ClassExpression) && Filler.disjoint?(@taxonomy, name, rule)
          return ":#{name} と必要条件の#{Filler.describe(rule.schema_key)}は排他的です。"
        end
      end
      nil
    end

    def contradiction(name, ancestors, rules)
      @schema.each_disjoint_pair_for(ancestors) do |a, b|
        return ":#{name} に必要な :#{a} と :#{b} は排他的です。" if ancestors.include?(a) && ancestors.include?(b)
      end
      data = rules.grep(Axioms::DataValuesFrom) + rules.grep(Axioms::HasValue) + rules.grep(Axioms::DataCardinality)
      reason = data_contradiction(data)
      return reason if reason

      rules.each do |rule|
        next unless (Filler.counted?(rule) && Filler.minimum(rule).positive?) || rule.is_a?(Axioms::HasValue)

        empty = @schema.empty_property_proof(rule.prop)
        return "#{empty.label}#{Filler.describe(rule.schema_key)}と矛盾します。" if empty
        next unless rule.is_a?(Axioms::HasValue) && rule.reference

        zero = rules.find do |bound|
          Filler.counted?(bound) && Filler.maximum(bound) == 0 && !Filler.scope(bound) &&
            @schema.super_properties_of(rule.prop).include?(bound.prop)
        end
        return "#{Filler.describe(rule.schema_key)}と#{Filler.describe(zero.schema_key)}は両立しません。" if zero
      end

      constraints = rules.select { |rule| Filler.restriction?(rule) || rule.is_a?(Axioms::ClassExpression) }
      if (pair = ObjectBounds.incompatible_pair(@schema, @taxonomy, constraints))
        return ObjectBounds.describe(*pair.take(3))
      end
      reason = incompatible_expression(name, constraints)
      return reason if reason

      constraints.each do |rule|
        if Filler.counted?(rule) && Filler.minimum(rule).positive? && (scope = Filler.scope(rule))
          if scope.is_a?(Axioms::IntersectionOf) && (conflict = @taxonomy.empty_scope_proof(scope))
            return "#{conflict.label}#{Filler.describe(rule.schema_key)}を満たす値は存在できません。"
          end
          @schema.super_properties_of(rule.prop).each do |name|
            range = @schema.property!(name).range
            next unless range && Filler.disjoint?(@taxonomy, range, scope)

            return ":#{name} の値域 :#{range} と#{Filler.describe(rule.schema_key)}が矛盾します。"
          end
        end
        if Filler.counted?(rule) && (upper = Filler.maximum(rule))
          parts = ObjectBounds.disjoint_minima(@taxonomy, constraints, rule.prop, upper + 1, Filler.scope(rule))
          return "#{ObjectBounds.describe_minima(rule.prop, parts)}#{Filler.describe(rule.schema_key)}と矛盾します。" if parts
        end
        next unless Filler.counted?(rule) && Filler.minimum(rule) > 1

        functional = @schema.super_properties_of(rule.prop).find { |p| ObjectBounds.functional(@schema, p) }
        return ":#{functional} の機能性と#{Filler.describe(rule.schema_key)}が矛盾します。" if functional
      end
      constraints.combination(2) do |a, b|
        next unless Filler.disjoint?(@taxonomy, a, b)

        return "#{Filler.describe(a.schema_key)}と#{Filler.describe(b.schema_key)}は両立しません。"
      end
      nil
    end
  end
end
