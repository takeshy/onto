# frozen_string_literal: true

module Onto
  # 名前付きの概念を仮定し、必要条件と同値定義を不動点まで展開する。
  # 個体を作らないため、キーや特定個体との同一視に依存しない。
  class Taxonomy
    Filler = Axioms::Filler

    def initialize(schema)
      @schema = schema
      @names = schema.concepts.keys.sort.freeze
      @known = @names.to_h { |name| [name, Set[name]] }
      @rules = @names.to_h { |name| [name, Set.new] }
      @steps = @names.to_h { |name| [name, []] }
      saturate
      [@known, @rules, @steps].each { |map| map.each_value(&:freeze).freeze }
      @analysis = SchemaAnalysis.new(schema, self)
      freeze
    end

    def ancestors_of(name) = @known.fetch(name)
    def requirements(name) = @rules.fetch(name)
    def super_properties_of(prop) = @schema.super_properties_of(prop)

    def concepts_disjoint?(a, b)
      left, right = ancestors_of(a), ancestors_of(b)
      @schema.each_disjoint_pair_for(left) do |x, y|
        return true if (left.include?(x) && right.include?(y)) || (left.include?(y) && right.include?(x))
      end
      false
    end

    def unsatisfiable_concepts = @analysis.names
    def explain_unsatisfiable(name) = @analysis.explain(name)

    def subsumption(child, parent)
      @schema.ancestors_of(child)
      @schema.ancestors_of(parent)
      ancestors_of(child).include?(parent) || explain_unsatisfiable(child) ? :entailed : :unknown
    end

    def explain_subsumption(child, parent)
      if subsumption(child, parent) == :unknown
        return ":#{child} が :#{parent} に含まれるかは未確定です。"
      end
      return ":#{child} は自身に含まれます。" if child == parent
      if (reason = explain_unsatisfiable(child))
        return ":#{child} は空なので :#{parent} に含まれます。#{reason}"
      end

      steps = @steps.fetch(child)
      steps.take(steps.index { |target, _| target == parent } + 1).map(&:last).join("\n")
    end

    def inferred_parents_of(child)
      declared = @schema.ancestors_of(child)
      return [].freeze if explain_unsatisfiable(child)

      strict = ancestors_of(child).reject { |p| ancestors_of(p).include?(child) }
      strict.reject do |p|
        declared.include?(p) || strict.any? { |q| ancestors_of(q).include?(p) && !ancestors_of(p).include?(q) }
      end.sort.freeze
    end

    private

    def saturate
      definitions = @schema.concepts.values.reject { |meta| meta.axioms.empty? }.sort_by(&:name)
      loop do
        count = @known.values.sum(&:size)
        @names.each do |child|
          ancestors_of(child).to_a.each do |name|
            meta = @schema.concepts.fetch(name)
            meta.parents.each { |p| add(child, p, ":#{name} の親は :#{p} です。") }
            meta.requirements.each { |rule| expand(child, name, rule) }
          end
          definitions.each do |meta|
            next if ancestors_of(child).include?(meta.name)
            next unless meta.conditions.all? { |part| implies?(child, part) }

            parts = meta.parents + meta.axioms
            text = parts.map { |part| Filler.describe(Filler.key(part)) }.join("、")
            add(child, meta.name, ":#{child} は :#{meta.name} の同値定義（#{text}）を満たします。")
          end
        end
        break if count == @known.values.sum(&:size)
      end
    end

    def add(child, parent, reason)
      return unless ancestors_of(child).add?(parent)

      @steps.fetch(child) << [parent, reason.freeze].freeze
    end

    def expand(child, name, rule)
      case rule
      when Symbol then add(child, rule, ":#{name} の必要条件に :#{rule} が含まれます。")
      when Axioms::IntersectionOf then rule.names.each { |part| expand(child, name, part) }
      when Axioms::ClassExpression, Axioms::HasValue, Axioms::DataValuesFrom, Axioms::Universal,
           Axioms::SomeValuesFrom, Axioms::Cardinality, Axioms::DataCardinality
        return unless requirements(child).add?(rule)

        text = ":#{name} の必要条件は#{Filler.describe(rule.schema_key)}です。"
        @steps.fetch(child) << [nil, text.freeze].freeze
        return unless Filler.minimum(rule).positive? || rule.is_a?(Axioms::HasValue) ||
                      (rule.is_a?(Axioms::DataValuesFrom) && rule.some?)

        spec = @schema.property!(rule.prop)
        props = spec.object? ? super_properties_of(rule.prop) : [rule.prop]
        props.each do |prop|
          domain = @schema.property!(prop).domain
          add(child, domain, ":#{prop} の定義域は :#{domain} です。") if domain
        end
      end
    end

    def implies?(child, target)
      rules = requirements(child)
      case target
      when Axioms::Parent then return ancestors_of(child).include?(target.name)
      when Symbol then return true if ancestors_of(child).include?(target)
      when Axioms::IntersectionOf then return target.names.all? { |part| implies?(child, part) }
      when Axioms::UnionOf then return true if target.names.any? { |part| implies?(child, part) }
      when Axioms::DataValuesFrom
        return data_implies?(rules, target)
      when Axioms::DataCardinality
        return target.covered_by?(DataBounds.for_rules(@schema.property!(target.prop), rules))
      when Axioms::ComplementOf
        return true if Filler.disjoint?(self, child, target.name)
      else
        return false unless Filler.condition?(target)
      end
      rules.any? { |rule| Filler.covers?(self, target, rule) }
    end

    def data_implies?(rules, target)
      limits = DataBounds.for_rules(@schema.property!(target.prop), rules)
      return true if !target.some? && limits.upper == 0

      bounds = target.range.unrestricted
      witnesses = []
      rules.each do |rule|
        next unless rule.respond_to?(:prop) && rule.prop == target.prop

        case rule
        when Axioms::DataValuesFrom
          if rule.some?
            witnesses << rule.range.interval
          else
            bounds = bounds.intersect(rule.range.interval)
          end
        when Axioms::HasValue
          return true if (target.some? || limits.upper == 1) && rule.candidates.all? { |v| target.range.include?(v) }
        end
      end
      witnesses.each { |interval| bounds = bounds.intersect(interval) } if limits.upper == 1
      return false if bounds.empty?
      return target.range.interval.covers?(bounds) unless target.some?

      (limits.lower.positive? && target.range.interval.covers?(bounds)) ||
        witnesses.any? do |range|
          possible = bounds.intersect(range)
          !possible.empty? && target.range.interval.covers?(possible)
        end
    end
  end
end
