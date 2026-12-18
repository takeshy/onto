# frozen_string_literal: true

module Onto
  # 名前付きの概念を仮定し、必要条件と同値定義を不動点まで展開する。
  # 個体を作らないため、キーや特定個体との同一視に依存しない。
  class Taxonomy
    Filler = Axioms::Filler
    Redundancy = Data.define(:concept, :kind, :target, :explain)

    def initialize(schema, omit: nil)
      @schema = schema
      @omit = omit
      @names = schema.concepts.keys.sort.freeze
      @known = @names.to_h { |name| [name, Set[name]] }
      @rules = @names.to_h { |name| [name, Set.new] }
      @steps = @names.to_h { |name| [name, []] }
      @disjoint = @names.to_h { |name| [name, {}] }
      loop do
        previous_empty = @analysis ? @analysis.names : []
        saturate
        @analysis = SchemaAnalysis.new(schema, self)
        break unless derive_disjointness || @analysis.names != previous_empty
      end
      [@known, @rules, @steps, @disjoint].each { |map| map.each_value(&:freeze).freeze }
      @inferred_disjoint = {}
      @names.each do |name|
        next if explain_unsatisfiable(name)

        others = @disjoint.fetch(name).keys.reject { |other| explain_unsatisfiable(other) }
        @inferred_disjoint[name] = others.sort.freeze unless others.empty?
      end
      @inferred_disjoint.freeze
      @consequences = {}
      @names.each do |child|
        next if explain_unsatisfiable(child)

        extra = ancestors_of(child) - schema.ancestors_of(child)
        @consequences[child] = extra.sort.freeze unless extra.empty?
      end
      @consequences.freeze
      @subclasses = {}
      @consequences.each do |child, parents|
        parents.each { |parent| (@subclasses[parent] ||= []) << child }
      end
      @subclasses.each_value(&:freeze).freeze
      freeze
    end

    attr_reader :schema, :consequences, :subclasses, :inferred_disjoint

    def ancestors_of(name) = @known.fetch(name)
    def requirements(name) = @rules.fetch(name)
    def super_properties_of(prop) = @schema.super_properties_of(prop)

    def concepts_disjoint?(a, b)
      left, right = ancestors_of(a), ancestors_of(b)
      return true if @disjoint.fetch(a).key?(b)

      @schema.each_disjoint_pair_for(left) do |x, y|
        return true if (left.include?(x) && right.include?(y)) || (left.include?(y) && right.include?(x))
      end
      false
    end

    def inferred_disjoint_with(name)
      @schema.ancestors_of(name)
      @inferred_disjoint.fetch(name, [].freeze)
    end

    def disjointness(a, b)
      @schema.ancestors_of(a)
      @schema.ancestors_of(b)
      concepts_disjoint?(a, b) || explain_unsatisfiable(a) || explain_unsatisfiable(b) ? :entailed : :unknown
    end

    def explain_disjointness(a, b)
      return ":#{a} と :#{b} の排他性は未確定です。" if disjointness(a, b) == :unknown

      reason = explain_unsatisfiable(a) || explain_unsatisfiable(b) || @disjoint.fetch(a)[b]
      ":#{a} と :#{b} は排他的です。#{reason || 'スキーマの排他宣言に基づきます。'}"
    end

    def unsatisfiable_concepts = @analysis.names
    def explain_unsatisfiable(name) = @analysis.explain(name)

    # 匿名式だけを再帰的にたどる。名前付き概念は前回の解析結果を使い、循環を避ける。
    def empty_scope_proof(scope)
      case scope
      when Symbol
        reason = @analysis&.explain(scope)
        return Evidence.new(:reason, scope, :empty, reason) if reason
      when Axioms::IntersectionOf
        conflict = scope.incompatibility(self)
        return conflict if conflict

        scope.names.each do |term|
          proof = empty_scope_proof(term)
          return proof if proof
        end
      when Axioms::UnionOf
        reasons = scope.names.map { |term| empty_scope_proof(term) }
        return Evidence.new(:empty_expression, nil, :empty, scope.schema_key, reasons) if reasons.all?
      when Axioms::SomeValuesFrom, Axioms::Cardinality
        return unless Filler.minimum(scope).positive?

        proof = @schema.empty_property_proof(scope.prop) || empty_scope_proof(Filler.scope(scope))
        return Evidence.new(:empty_expression, nil, :empty, scope.schema_key, [proof]) if proof
      end
      nil
    end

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

    def equivalent_concepts(name)
      @schema.ancestors_of(name)
      @names.select do |other|
        name != other && subsumption(name, other) == :entailed && subsumption(other, name) == :entailed
      end.freeze
    end

    def explain_equivalence(a, b)
      [explain_subsumption(a, b), explain_subsumption(b, a)].uniq.join("\n")
    end

    # 一度に一つだけ必要条件を外して再推論する。同値定義の親は逆方向にも効くので除外する。
    def redundant_axioms
      results = []
      @names.each do |name|
        next if explain_unsatisfiable(name)

        meta = @schema.concepts.fetch(name)
        if meta.axioms.empty?
          meta.parents.each_with_index do |parent, i|
            reduced = self.class.new(@schema, omit: [name, :parent, i])
            next unless reduced.subsumption(name, parent) == :entailed

            text = reduced.explain_subsumption(name, parent)
            results << Redundancy.new(name, :sub_class_of, parent, text.freeze)
          end
        end
        meta.restrictions.each_with_index do |rule, i|
          reduced = self.class.new(@schema, omit: [name, :restriction, i])
          next unless reduced.implies?(name, rule)

          text = ":#{name} はこの公理を除いても#{Filler.describe(rule.schema_key)}を満たします。"
          results << Redundancy.new(name, :sub_class_of, rule.schema_key, text.freeze)
        end
      end
      results.freeze
    end

    # 推論した階層は通常のスキーマ出力と混ぜない。空概念からの自明な辺は省く。
    def to_turtle
      lines = ["@prefix : <#{@schema.prefix}> .", "@prefix owl: <http://www.w3.org/2002/07/owl#> .",
               "@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .", ""]
      @names.each do |name|
        if explain_unsatisfiable(name)
          lines << ":#{name} owl:equivalentClass owl:Nothing ."
          next
        end
        equivalent_concepts(name).each do |other|
          lines << ":#{name} owl:equivalentClass :#{other} ." if name < other
        end
        inferred_parents_of(name).each { |p| lines << ":#{name} rdfs:subClassOf :#{p} ." }
        inferred_disjoint_with(name).each do |other|
          lines << ":#{name} owl:disjointWith :#{other} ." if name < other
        end
      end
      lines.join("\n")
    end

    private

    def derive_disjointness
      changed = false
      viable = @names.reject { |name| explain_unsatisfiable(name) }
      viable.combination(2) do |a, b|
        next if @schema.disjoint_pairs.include?([a, b]) || @disjoint.fetch(a).key?(b)
        next if ancestors_of(a).include?(b) || ancestors_of(b).include?(a)
        if requirements(a).empty? && requirements(b).empty?
          next if ancestors_of(a).one? && ancestors_of(b).one?
          next unless concepts_disjoint?(a, b)
        end

        reason = @analysis.joint_conflict(a, b)
        next unless reason

        @disjoint[a][b] = @disjoint[b][a] = reason.freeze
        changed = true
      end
      changed
    end

    def saturate
      definitions = @schema.concepts.values.reject { |meta| meta.axioms.empty? }.sort_by(&:name)
      # 空の概念が単独の補集合と同値なら、その内側はすべての個体を覆う。
      # 親や他の同値条件がある場合、どの条件が成立しないかは決められない。
      covers = definitions.filter_map do |meta|
        next unless @analysis&.explain(meta.name) && meta.conditions.one?

        expr = meta.axioms.first
        [meta.name, expr.name] if expr.is_a?(Axioms::ComplementOf)
      end
      loop do
        count = @known.values.sum(&:size)
        @names.each do |child|
          covers.each do |owner, scope|
            names = scope.is_a?(Axioms::UnionOf) ? scope.names : [scope]
            next unless names.all?(Symbol)

            possible = names.reject { |type| concepts_disjoint?(child, type) || @analysis.explain(type) }
            next unless possible.one?

            text = ":#{owner} が空なので、#{Filler.describe(Filler.key(scope))}のうち :#{child} の候補は :#{possible.first} だけです。"
            add(child, possible.first, text)
          end
          ancestors_of(child).to_a.each do |name|
            meta = @schema.concepts.fetch(name)
            meta.parents.each_with_index do |p, i|
              add(child, p, ":#{name} の親は :#{p} です。") unless @omit == [name, :parent, i]
            end
            meta.axioms.each { |rule| expand(child, name, rule) }
            meta.restrictions.each_with_index do |rule, i|
              expand(child, name, rule) unless @omit == [name, :restriction, i]
            end
          end
          expand_choices(child)
          rules = requirements(child)
          CardinalityImplications.each(self, rules) do |kind, rule, sources|
            rules.add(rule)
            facts = sources.map { |r| Filler.describe(r.schema_key) }.join("、")
            text = "#{facts}から、#{CardinalityImplications.describe(kind, rule.schema_key, sources.first.schema_key)}"
            @steps.fetch(child) << [nil, text.freeze].freeze
          end
          definitions.each do |meta|
            next if ancestors_of(child).include?(meta.name)
            next unless meta.conditions.all? { |part| implies?(child, part) }

            parts = meta.parents + meta.axioms
            text = parts.map { |part| Filler.describe(Filler.key(part)) }.join("、")
            meta.axioms.each { |rule| record_scope_step(child, rule) }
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

    # 参照先が匿名でも、下限を広い型へ引き継いだ根拠を説明する。
    def record_scope_step(child, target)
      if target.is_a?(Axioms::Universal) && (proof = target.schema_evidence(self))
        @steps.fetch(child) << [nil, proof.label.freeze].freeze
      end
      return unless Filler.counted?(target) && Filler.minimum(target).positive?

      general = Filler.scope(target)
      if (parts = ObjectBounds.disjoint_minima(self, requirements(child), target.prop, Filler.minimum(target), general))
        @steps.fetch(child) << [nil, ObjectBounds.describe_minima(target.prop, parts).freeze].freeze
        return
      end
      return unless general.is_a?(Symbol)

      source = requirements(child).find do |rule|
        Filler.counted?(rule) && Filler.minimum(rule) >= Filler.minimum(target) &&
          Filler.scope(rule).is_a?(Symbol) && Filler.includes_scope?(self, target, rule)
      end
      return unless source

      specific = Filler.scope(source)
      return if specific == general

      text = ":#{source.prop} の参照先について、:#{specific} は :#{general} に含まれます。"
      @steps.fetch(child) << [nil, text.freeze].freeze
    end

    # 和集合のどの枝に属していても証明できる型だけを採用する。
    def expand_choices(child)
      requirements(child).grep(Axioms::UnionOf).each do |choice|
        possible = choice.names.reject { |part| Filler.disjoint?(self, child, part) }
        next if possible.empty?

        common = if possible.all?(Symbol)
                   possible.map { |part| ancestors_of(part) }.reduce(:&).to_a
                 else
                   @names.select { |type| possible.all? { |part| Filler.covers?(self, type, part) } }
                 end
        common.each do |parent|
          next if ancestors_of(child).include?(parent)

          add(child, parent, "#{Filler.describe(choice.schema_key)}の残る候補はすべて :#{parent} に属します。")
        end
      end
    end

    def expand(child, name, rule)
      if rule.is_a?(Axioms::ComplementOf) && rule.name.is_a?(Axioms::ComplementOf)
        expand(child, name, rule.name.name)
      end
      case rule
      when Symbol then add(child, rule, ":#{name} の必要条件に :#{rule} が含まれます。")
      when Axioms::IntersectionOf then rule.names.each { |part| expand(child, name, part) }
      when Axioms::ClassExpression, Axioms::HasValue, Axioms::DataValuesFrom, Axioms::Universal,
           Axioms::SomeValuesFrom, Axioms::Cardinality, Axioms::DataCardinality
        return unless requirements(child).add?(rule)

        text = ":#{name} の必要条件は#{Filler.describe(rule.schema_key)}です。"
        @steps.fetch(child) << [nil, text.freeze].freeze
        if rule.is_a?(Axioms::ComplementOf) && Filler.counted?(rule.name)
          implied = Axioms::DeniedRestriction.new(rule.name).implied_rule
          expand(child, name, implied) if implied
        end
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
      when Axioms::UnionOf
        return true if target.names.any? { |part| implies?(child, part) }
        return true if target.case_split { |part| implies?(child, part) }
      when Axioms::DataValuesFrom
        return data_implies?(rules, target)
      when Axioms::DataCardinality
        return target.covered_by?(DataBounds.for_rules(@schema.property!(target.prop), rules))
      when Axioms::Cardinality, Axioms::SomeValuesFrom
        return count_implies?(rules, target)
      when Axioms::Universal
        return true if target.schema_evidence(self)
        return true if rules.any? { |r| target.implied_by_zero?(self, r) }
      when Axioms::ComplementOf
        operand = target.name
        return true if empty_scope_proof(operand)
        return true if Filler.disjoint?(self, child, target.name)
      else
        return false unless Filler.condition?(target)
      end
      rules.any? { |rule| Filler.covers?(self, target, rule) }
    end
    protected :implies?

    # 下限は部分集合から、上限は上位集合から独立に証明する。
    def count_implies?(rules, target)
      lower, upper = Filler.minimum(target), Filler.maximum(target)
      enough = lower.zero? || rules.any? do |rule|
        next false unless Filler.counted?(rule) && Filler.minimum(rule) >= lower

        supers = super_properties_of(rule.prop)
        next false unless supers.include?(target.prop)
        next true if Filler.covers?(self, Filler.scope(target), Filler.scope(rule))

        rules.any? do |all|
          all.is_a?(Axioms::Universal) && supers.include?(all.prop) && all.implies?(self, Filler.scope(target))
        end
      end
      return false unless enough || ObjectBounds.disjoint_minima(self, rules, target.prop, lower, Filler.scope(target))
      return true unless upper
      return true if @schema.empty_property_proof(target.prop)
      return true if empty_scope_proof(Filler.scope(target))
      return true if upper >= 1 && super_properties_of(target.prop).any? { |p| ObjectBounds.functional(@schema, p) }

      rules.any? do |rule|
        if rule.is_a?(Axioms::Universal)
          next super_properties_of(target.prop).include?(rule.prop) && rule.excludes?(self, Filler.scope(target))
        end
        Filler.counted?(rule) && Filler.maximum(rule) && Filler.maximum(rule) <= upper &&
          Filler.includes_scope?(self, rule, target)
      end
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
