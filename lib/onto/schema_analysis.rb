# frozen_string_literal: true

module Onto
  # 個体や Ruby のフックを実行せず、必要条件だけで空と証明できる概念を探す。
  class SchemaAnalysis
    Filler = Axioms::Filler

    def initialize(schema, taxonomy)
      @schema = schema
      @taxonomy = taxonomy
      @reasons = {}
      dependents = Hash.new { |h, k| h[k] = [] }
      schema.concepts.each_key do |name|
        ancestors = taxonomy.ancestors_of(name)
        rules = taxonomy.requirements(name).to_a
        reason = contradiction(name, ancestors, rules)
        @reasons[name] = reason.freeze if reason
        rules.each do |rule|
          next unless Filler.counted?(rule) && Filler.minimum(rule).positive?

          target = Filler.scope(rule)
          dependents[target] << [name, rule.prop] if target.is_a?(Symbol)
        end
      end
      queue = @reasons.keys
      queue.each do |empty|
        dependents[empty].each do |name, prop|
          next if @reasons.key?(name)

          @reasons[name] = ":#{prop} に所属不能な :#{empty} の個体が必要です。".freeze
          queue << name
        end
      end
      @reasons.freeze
      freeze
    end

    def names = @reasons.keys.sort.freeze

    def explain(name)
      @schema.ancestors_of(name)
      @reasons[name]
    end

    private

    def contradiction(name, ancestors, rules)
      @schema.each_disjoint_pair_for(ancestors) do |a, b|
        return ":#{name} に必要な :#{a} と :#{b} は排他的です。" if ancestors.include?(a) && ancestors.include?(b)
      end
      constraints = rules.select { |rule| Filler.restriction?(rule) || rule.is_a?(Axioms::ClassExpression) }
      constraints.each do |rule|
        if rule.is_a?(Axioms::IntersectionOf) && rule.incompatibility(@schema)
          return "必要な積集合の#{Filler.describe(rule.schema_key)}に排他的な条件があります。"
        end
        if rule.is_a?(Axioms::ClassExpression) && Filler.disjoint?(@schema, name, rule)
          return ":#{name} と必要条件の#{Filler.describe(rule.schema_key)}は排他的です。"
        end
        next unless Filler.counted?(rule) && Filler.minimum(rule) > 1

        functional = @schema.super_properties_of(rule.prop).find { |p| @schema.property!(p).functional }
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
