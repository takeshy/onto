# frozen_string_literal: true

module Onto
  class ProjectionError < ArgumentError; end

  # 1 回の推論だけで使う。祖先を含む既知の型集合に、確定した型だけを追加する。
  class Reasoner < Context
    include Consistency

    def initialize(schema, records, different_pairs = Set.new.freeze, asserted_identity_pairs: Set.new.freeze, sources: {}.freeze)
      @sources = sources
      types = records.transform_values do |rec|
        rec.asserted_types.each_with_object(Set.new) do |t, set|
          set.merge(schema.ancestors_of(t))
        end
      end
      super(schema, records, types, different_pairs, exclusions: {}, identity: Identity.new(asserted_identity_pairs),
            count_differences: {}, expressions: {}, restrictions: {})
      @proofs = records.transform_values { {} }
      records.each do |id, record|
        record.negative_types.each do |type|
          facts = record.source_evidence(:not_a, type)
          (@exclusions[id] ||= {})[type] = Evidence.new(:negative_type, id, :not_a, type, facts)
        end
        record.asserted_types.each do |type|
          @proofs[id][type] = Evidence.new(:asserted, id, :type, type, record.source_evidence(:type, type))
        end
        record.asserted_types.each { |type| inherit_proof(id, type) }
      end
    end

    def run
      infer.project(@schema, @records, @different_pairs, @sources)
    end

    def infer
      share_types
      value_rules = {}
      required_domains = {}
      expressions = []
      has_singles = false
      keys = {}
      bounds = {}
      has_closures = @records.each_value.any? { |record| !record.closed_properties.empty? }
      @schema.concepts.each do |type, meta|
        keys[type] = meta.keys unless meta.keys.empty?
        meta.requirements.grep(Axioms::ClassExpression).each { |rule| expressions << [meta, rule] }
        meta.axioms.grep(Axioms::SomeValuesFrom).each { |rule| expressions << [meta, rule] }
        rules = meta.requirements.grep(Axioms::HasValue)
        # 複数の候補からは特定の一値を要求できない。
        rules.reject! { |rule| rule.instance_of?(Axioms::HasValue) && rule.candidates.size > 1 }
        data = meta.requirements.grep(Axioms::DataValuesFrom).select(&:some?)
        rules.concat(data)
        some = meta.requirements.grep(Axioms::SomeValuesFrom)
        counts = meta.requirements.grep(Axioms::Cardinality)
        rules.concat((some + counts).select { |rule| needs_reference?(rule) })
        data_counts = meta.requirements.grep(Axioms::DataCardinality)
        rules.concat(data_counts.select(&:requires_value?))
        with_domain = (data + some + (counts + data_counts).select(&:requires_value?)).select do |rule|
          domain_properties(rule.prop).any?
        end
        required_domains[type] = with_domain unless with_domain.empty?
        value_rules[type] = rules unless rules.empty?
        has_singles ||= counts.any? { |rule| rule.respond_to?(:maximum) && rule.maximum == 1 }
        active = counts.select { |rule| rule.qualifier || (has_closures && rule.requires_value?) }
        active.concat(some)
        bounds[type] = active unless active.empty?
      end
      required, = required_consequences(value_rules)
      refresh = !required.empty?
      loop do
        # 新しい値は関係の推論、domain/range、全称制約や別の同値定義へ波及する。
        if refresh
          @relations = Relations.new(@schema, @records, required: required, identity: @identity, denied: denied_values)
        end
        infer_property_types
        propagate_universals(@records.each_key)
        classify
        expression_added = propagate_expressions(expressions)
        implied = infer_cardinality_restrictions
        domain_added = infer_required_domains(required_domains)
        counted = propagate_bounds(bounds)
        merged = infer_identity(has_singles, has_closures)
        keys.each do |type, declarations|
          declarations.each { |key| merged = true if infer_key(type, key) }
        end
        shared = share_types
        additions, excluded = required_consequences(value_rules)
        refresh = merged || counted || !additions.empty? || (expression_added && @schema.definition_index.mixed?)
        break unless refresh || shared || excluded || domain_added || expression_added || implied || propagate_subsumptions

        required.concat(additions)
      end
      check_consistency!(has_closures)
      check_single_values!
      @exclusions.each_value(&:freeze)
      @exclusions.freeze
      @expressions.each_value(&:freeze)
      @expressions.freeze
      @restrictions.each_value(&:freeze)
      @restrictions.freeze
      @proofs.each_value(&:freeze)
      @types_map.each_value(&:freeze)
      InferenceState.new(@types_map.freeze, @proofs.freeze, @exclusions, @expressions, @restrictions,
                         @count_differences.freeze, @identity.freeze, @relations, required.freeze)
    end

    def evidence(id, type)
      @proofs.fetch(id).fetch(type)
    end

    def value_evidence(id, prop, value, premises = [])
      derived = @relations.proof(id, prop, value)
      return derived if derived && premises.empty?

      premises = [derived, *premises] if derived
      record = @records[id]
      if !derived && record && !record.fact_sources.empty?
        premises = premises + record.source_evidence(:value, prop, value)
      end
      Evidence.new(:value, id, prop, value, premises)
    end

    private

    # 個体ごとの直接の証明を優先し、残った包含の帰結を次の推論へ渡す。
    def propagate_subsumptions
      taxonomy = @schema.taxonomy
      empty = taxonomy.unsatisfiable_concepts
      return false if taxonomy.consequences.empty? && taxonomy.inferred_disjoint.empty? && empty.empty?

      changed = false
      @types_map.each do |id, types|
        empty.each do |name|
          next if types.include?(name) || disjoint_from?(id, name)

          reason = Evidence.new(:reason, name, :empty, taxonomy.explain_unsatisfiable(name))
          (@exclusions[id] ||= {})[name] = Evidence.new(:empty_class, id, :not_a, name, [reason])
          changed = true
        end
        types.to_a.each do |child|
          taxonomy.inferred_disjoint[child]&.each do |other|
            next if disjoint_from?(id, other)

            text = taxonomy.explain_disjointness(child, other).freeze
            facts = [evidence(id, child), Evidence.new(:reason, child, :disjoint_with, text)]
            (@exclusions[id] ||= {})[other] = Evidence.new(:schema_disjoint, id, :not_a, other, facts)
            changed = true
          end
          taxonomy.consequences[child]&.each do |parent|
            next if types.include?(parent)

            facts = subsumption_facts(child, parent, evidence(id, child))
            @proofs[id][parent] = Evidence.new(:subsumption, id, :type, parent, facts)
            inherit_proof(id, parent)
            types.merge(@schema.ancestors_of(parent))
            changed = true
          end
        end
        # 上位概念への非所属は、推論で判明した下位概念にも及ぶ。
        @exclusions[id]&.keys&.each do |parent|
          taxonomy.subclasses[parent]&.each do |child|
            next if disjoint_from?(id, child)

            facts = subsumption_facts(child, parent, @exclusions[id].fetch(parent))
            @exclusions[id][child] = Evidence.new(:excluded_subclass, id, :not_a, child, facts)
            changed = true
          end
        end
      end
      changed
    end

    def subsumption_facts(child, parent, premise)
      facts = [premise]
      @schema.taxonomy.explain_subsumption(child, parent).each_line(chomp: true) do |line|
        facts << Evidence.new(:reason, child, :sub_class_of, line.freeze)
      end
      facts
    end

    def propagate_expressions(expressions)
      return false if expressions.empty? && @expressions.empty?

      changed = false
      apply = lambda do |proof, rule = nil|
        if rule
          added = Axioms::Filler.condition?(rule) ? add_restriction(rule, proof) : add_expression(rule, proof)
          changed = true if added
          next
        end

        id, target = proof.subject, proof.object
        if proof.predicate == :not_a
          excluded = (@exclusions[id] ||= {})
          next if excluded.key?(target)

          excluded[target] = proof
        else
          next if @types_map.fetch(id).include?(target)

          @proofs[id][target] = proof
          inherit_proof(id, target)
          @types_map[id].merge(@schema.ancestors_of(target))
        end
        changed = true
      end
      @expressions.each do |id, requirements|
        # 展開中に追加した部分式は次の反復で検査する。
        requirements.values.each { |rule, proof| rule.require_true(self, id, proof, &apply) }
      end
      unless expressions.empty?
        @types_map.each_key do |id|
          expressions.each do |meta, rule|
            if rule.is_a?(Axioms::SomeValuesFrom)
              rule.each_denied_consequence(self, id, meta, &apply)
            else
              rule.each_consequence(self, id, meta, &apply)
            end
          end
        end
      end
      changed
    end

    def add_expression(rule, proof)
      requirements = (@expressions[proof.subject] ||= {})
      return false if requirements.key?(rule.schema_key)

      requirements[rule.schema_key] = [rule, proof].freeze
      true
    end

    # 参照先を作らずに、その個体に課された入れ子の制約と根拠だけを保持する。
    def add_restriction(rule, proof)
      requirements = (@restrictions[proof.subject] ||= {})
      key = rule.schema_key
      return false if requirements.key?(key)

      requirements[key] = [rule, proof].freeze
      true
    end

    # 具体的な値が不明でも、存在が保証されれば domain は確定する。
    def domain_properties(name)
      spec = @schema.property!(name)
      props = spec.object? ? @schema.super_properties_of(name) : [name]
      props.select { |prop| @schema.property!(prop).domain }
    end

    def infer_required_domains(rules)
      return false if rules.empty? && @restrictions.empty?

      changed = false
      @types_map.each do |id, types|
        @restrictions[id]&.each_value do |rule, proof|
          next unless rule.is_a?(Axioms::SomeValuesFrom) || (rule.is_a?(Axioms::Cardinality) && rule.requires_value?) ||
                      (rule.is_a?(Axioms::DataValuesFrom) && rule.some?) ||
                      (rule.is_a?(Axioms::DataCardinality) && rule.requires_value?)

          domain_properties(rule.prop).each do |name|
            domain = @schema.property!(name).domain
            next if types.include?(domain)

            add_property_type(id, domain, :domain, name, proof)
            changed = true
          end
        end
        types.to_a.each do |type|
          rules[type]&.each do |rule|
            domain_properties(rule.prop).each do |name|
              domain = @schema.property!(name).domain
              next if types.include?(domain)

              add_property_type(id, domain, :domain, name, rule.requirement(evidence(id, type)))
              changed = true
            end
          end
        end
      end
      changed
    end

    def infer_cardinality_restrictions
      return false if @size_rules.empty? && @restrictions.empty?

      changed = false
      @types_map.each_key do |id|
        sources = {}
        each_size_rule(id) { |rule, proof| sources[rule] = proof }
        add_property_bounds(id, sources) unless @schema.disjoint_property_pairs.empty?
        next if sources.empty?

        # 型の必要数と、実際に確認した値の個数を同じ下限として扱う。
        sources.keys.select { |r| r.respond_to?(:maximum) && !r.qualifier }.map(&:prop).uniq.each do |prop|
          observed_minima(id, prop) { |rule, proof| sources[rule] = proof }
        end
        each_universal(id) { |rule, proof| sources[rule] = proof }
        CardinalityImplications.each(@schema.taxonomy, sources.keys) do |kind, rule, reasons|
          facts = reasons.map do |reason|
            source = sources.fetch(reason)
            next source if source.object == reason.schema_key
            next source if %i[min_cardinality upper_bound functional inverse_functional].include?(source.kind)

            meta = @schema.concepts[source.object] if source.object.is_a?(Symbol)
            meta = nil unless meta&.requirements&.include?(reason)
            reason.requirement_evidence(source, meta)
          end
          proof = Evidence.new(kind, id, rule.prop, rule.schema_key.freeze, facts)
          sources[rule] = proof
          changed = true if add_restriction(rule, proof)
        end
      end
      changed
    end

    # 閉鎖と機能性による上限も、個体に明示した上限と同じ計算に渡す。
    def add_property_bounds(id, sources)
      observed_children(id) { |rule, proof| sources[rule] = proof }
      parents = sources.keys.select { |r| needs_reference?(r) }.flat_map { |r| @schema.super_properties_of(r.prop).to_a }
      parents.uniq.each do |prop|
        next unless closure_owner(id, prop) || ObjectBounds.functional(@schema, prop)

        bound = upper_bound(id, prop, Float::INFINITY)
        sources[Axioms::MaxCardinality.new(prop, bound.object)] = bound
      end
    end

    def observed_children(id, &block)
      (@records.fetch(id).props.keys | inferred_properties(id).keys).each do |prop|
        next if @schema.property!(prop).super_properties.empty?

        strongest_minimum(id, prop, Array(property_value(id, prop)).uniq, &block)
        observed_minima(id, prop, &block)
      end
    end

    def observed_minima(id, prop, &block)
      groups = {}
      Array(property_value(id, prop)).uniq.each do |target|
        @types_map[target]&.each { |type| (groups[type] ||= []) << target }
      end
      groups.each do |type, targets|
        strongest_minimum(id, prop, targets, is_a: type, &block)
      end
    end

    # ID の個数は探索の上限。相異性を証明できた個数だけを採用する。
    def strongest_minimum(id, prop, targets, **options)
      low, high = 1, targets.size
      best = nil
      while low <= high
        count = (low + high) / 2
        rule = Axioms::MinCardinality.new(prop, count, **options)
        if (proof = rule.witness_evidence(self, id, targets))
          best = [rule, proof]
          low = count + 1
        else
          high = count - 1
        end
      end
      yield(*best) if best
    end

    def each_bound(counts)
      @types_map.each do |id, types|
        # 自己参照で新たに得た制約は次の反復で調べる。
        @restrictions[id]&.values&.each do |rule, proof|
          yield id, rule, proof if Axioms::Filler.counted?(rule) || rule.is_a?(Axioms::DeniedRestriction)
        end
        types.to_a.each do |type|
          counts[type]&.each { |rule| yield id, rule, evidence(id, type) }
        end
      end
    end

    def propagate_bounds(counts)
      return false if counts.empty? && @restrictions.empty?

      changed = false
      each_bound(counts) do |id, rule, membership|
        rule.each_consequence(self, id, membership) do |proof, scope|
          value, target = proof.subject, proof.object
          case proof.kind
          when :nested_some, :nested_all, :nested_count, :denied_restriction
            next unless add_restriction(scope, proof)
          when :universal_union, :required_union, :count_union,
               :universal_expression, :count_expression, :required_expression, :limit_expression
            next unless add_expression(scope, proof)
          when :limit_exclusion, :count_exclusion, :required_exclusion, :excluded
            next if @exclusions[value]&.key?(target)

            (@exclusions[value] ||= {})[target] = proof
          when :same_as
            next unless @identity.connect(value, target, proof.premises)
          when :required_member, :limit_member, :common_type, :universal_type
            next if @types_map.fetch(value).include?(target)

            @proofs[value][target] = proof
            inherit_proof(value, target)
            @types_map.fetch(value).merge(@schema.ancestors_of(target))
          when :count_difference
            @count_differences[[value, target].sort.freeze] = proof
          end
          changed = true
        end
      end
      changed
    end

    # 項目ごとに値を索引化し、候補の少ない項目から照合する。多値の直積は作らない。
    def infer_key(type, key)
      index = key.to_h { |prop| [prop, {}] }
      changed = false
      @types_map.each do |id, types|
        next unless types.include?(type)

        values = key.to_h { |prop| [prop, Array(property_value(id, prop)).uniq] }
        next if values.any? { |_, list| list.empty? }

        lists = values.map { |prop, list| index[prop].values_at(*list).compact }
        candidates = lists.min_by { |groups| groups.sum(&:size) }.flatten(1).uniq
        covered = false
        candidates.each do |other|
          # 全項目の値が既存の候補に含まれる行は、以降の照合でもその候補で代用できる。
          covered = values.all? { |prop, list| (list - Array(property_value(other, prop))).empty? }
          unless same_as?(other, id)
            match = key_match(type, key, values, other, id)
            changed = true if match && @identity.connect(other, id, [match])
          end
          break if covered
        end
        next if covered

        values.each do |prop, list|
          list.each { |value| (index[prop][value] ||= []) << id }
        end
      end
      changed
    end

    def key_match(type, key, values, other, id)
      facts = [evidence(other, type), evidence(id, type)]
      values.each do |prop, list|
        common = list & Array(property_value(other, prop))
        return if common.empty?

        facts << value_evidence(other, prop, common.first) << value_evidence(id, prop, common.first)
      end
      Evidence.new(:has_key, type, :has_key, key, facts)
    end

    # functional は終点を、inverse_functional は始点を同一視する。
    def infer_identity(has_singles, has_closures)
      changed = false
      @relations.inverse_functional_sources.each do |prop, targets|
        targets.each do |target, sources|
          next if sources.size < 2

          first, *others = sources.values
          limit = Evidence.new(:inverse_functional, target, prop, 1)
          others.each do |other|
            changed = true if @identity.connect(first.subject, other.subject, [limit, first, other])
          end
        end
      end
      @relations.functional_groups.each do |edges|
        first = edges.first
        limit = Evidence.new(:functional, first.subject, first.predicate, 1)
        changed = true if identify_targets(edges, limit)
      end
      return changed unless has_singles || has_closures || !@restrictions.empty?

      @types_map.each_key do |id|
        closed = @records.fetch(id).closed_properties
        next unless has_singles || @restrictions.key?(id) || !closed.empty?

        each_size_rule(id) do |rule, proof|
          next unless rule.respond_to?(:maximum) && rule.maximum == 1

          values = rule.matching_values(self, id)
          next if values.size < 2

          limit = Evidence.cardinality(:upper_bound, id, rule.prop, 1, rule.qualifier, [proof])
          edges = values.map { |value| rule.matching_evidence(self, id, value) }
          changed = true if identify_targets(edges, limit)
        end
        closed.each do |prop|
          next unless inferred_properties(id).key?(prop)

          values = Array(property_value(id, prop)).uniq
          next if values.size < 2

          limit = upper_bound(id, prop, 1)
          next unless limit && limit.object == 1

          edges = values.map { |value| value_evidence(id, prop, value) }
          changed = true if identify_targets(edges, limit)
        end
      end
      changed
    end

    def identify_targets(edges, limit)
      first = edges.first
      changed = false
      edges.drop(1).each do |other|
        changed = true if @identity.connect(first.object, other.object, [limit, first, other])
      end
      changed
    end

    def share_types
      changed = false
      @identity.each_group do |members|
        registered = members.select { |id| @records.key?(id) }
        next if registered.size < 2

        sources = {}
        negatives = {}
        choices = {}
        restrictions = {}
        registered.each do |id|
          @types_map.fetch(id).each { |type| sources[type] ||= id }
          @exclusions[id]&.each { |type, proof| negatives[type] ||= proof }
          @expressions[id]&.each { |names, entry| choices[names] ||= entry }
          @restrictions[id]&.each { |key, entry| restrictions[key] ||= entry }
        end
        registered.each do |id|
          sources.each do |type, source|
            next unless @types_map.fetch(id).add?(type)

            facts = [identity_evidence(id, source), evidence(source, type)]
            @proofs[id][type] = Evidence.new(:same_type, id, :type, type, facts)
            changed = true
          end
          negatives.each do |type, proof|
            next if @exclusions[id]&.key?(type)

            facts = [identity_evidence(id, proof.subject), proof]
            (@exclusions[id] ||= {})[type] = Evidence.new(:same_exclusion, id, :not_a, type, facts)
            changed = true
          end
          choices.each do |key, (rule, proof)|
            next if @expressions[id]&.key?(key)

            facts = [identity_evidence(id, proof.subject), proof]
            shared = if rule.is_a?(Axioms::UnionOf)
                       Evidence.new(:same_union, id, :union, rule.keys, facts)
                     else
                       Evidence.new(:same_expression, id, :satisfies, key, facts)
                     end
            add_expression(rule, shared)
            changed = true
          end
          restrictions.each do |key, (rule, proof)|
            next if @restrictions[id]&.key?(key)

            facts = [identity_evidence(id, proof.subject), proof]
            kind = case rule
                   when Axioms::DeniedRestriction then :same_denial
                   when Axioms::Universal then :same_all
                   when Axioms::Cardinality then :same_count
                   when Axioms::HasValue, Axioms::DataValuesFrom, Axioms::DataCardinality then :same_expression
                   else :same_some
                   end
            add_restriction(rule, Evidence.new(kind, id, rule.prop, proof.object, facts))
            changed = true
          end
        end
      end
      changed
    end

    def denied_values
      denied = []
      @restrictions.each do |id, entries|
        entries.each_value do |rule, proof|
          next unless rule.is_a?(Axioms::DeniedRestriction) && rule.original.is_a?(Axioms::HasValue)

          rule.original.candidates.each { |value| denied << [id, rule.prop, value, proof] }
        end
      end
      denied
    end

    def needs_reference?(rule)
      Axioms::Filler.minimum(rule).positive? && !@schema.property!(rule.prop).super_properties.empty?
    end

    # 上位の候補が必要数と一致するときだけ、未確定の辺を補う。
    def each_required_value(id, rule, membership, &block)
      return rule.each_required_value(self, id, membership, &block) if rule.respond_to?(:each_required_value)
      return unless Axioms::Filler.counted?(rule) && needs_reference?(rule)

      prop = rule.prop
      known = Array(property_value(id, prop))
      minimum = Axioms::Filler.minimum(rule)
      if minimum == 1 && known.empty?
        each_single_target(id, prop, registered_only: false) do |target, facts|
          yield Evidence.new(:required_reference, id, prop, target, [rule.requirement(membership), *facts])
          return
        end
      end
      each_closed_bound(id, prop, minimum, Axioms::Filler.scope(rule)) do |bound, candidates|
        next unless candidates.size == minimum

        (candidates - known).each do |target|
          yield Evidence.new(:required_reference, id, prop, target, [rule.requirement(membership), bound])
        end
      end
    end

    # 上位の全枠を占める排他的な枝のうち、候補が一つに絞れた辺だけを足す。
    def each_partition_consequence(id, &block)
      sources = {}
      limits = {}
      each_size_rule(id) do |rule, proof|
        sources[rule] = proof if needs_reference?(rule)
        limits[rule] = proof if rule.respond_to?(:maximum) && rule.qualifier && rule.maximum.positive?
      end
      observed_children(id) { |rule, proof| sources[rule] = proof } unless @schema.disjoint_property_pairs.empty?
      return if sources.empty?

      bounds = PropertyBounds.new(@schema, sources.keys)
      bounds.each_group do |parent, parts, total|
        values = Array(property_value(id, parent)).uniq
        next if values.empty?
        limit = upper_bound(id, parent, total)
        limit ||= upper_bound(id, parent, total + values.size - 1) if parts.one? && values.size > 1
        next unless limit && limit.object >= total
        partition_values(id, parent, parts, sources, values, limit, remaining: limit.object - total, &block)
      end
      # 型付き上限が埋まっても、型が未確定の値や対象外の値は振り分けない。
      limits.each do |rule, proof|
        values = Array(property_value(id, rule.prop)).uniq.select { |value| @records.key?(value) }
        next if values.empty?

        bounds.for_scope(@schema.taxonomy, rule.qualifier)&.each_group do |parent, parts, total|
          next unless parent == rule.prop && total == rule.maximum

          partition_values(id, parent, parts, sources, values, rule.requirement(proof), qualified: rule, &block)
        end
      end
    end

    def partition_values(id, parent, parts, sources, values, limit, remaining: 0, qualified: nil)
      known = parts.flat_map { |r| Array(property_value(id, r.prop)) }
      (values - known).each do |value|
        outside = []
        if remaining.positive?
          outside = outside_minimum(id, parent, remaining, nil, parts.first.prop, distinct_from: value)
          next unless outside
        end
        denials = {}
        parts.each do |r|
          proof = negative_property_proof(id, r.prop, value)
          proof ||= reference_limit(id, r.prop, value) if parts.size > 1
          denials[r] = proof if proof
        end
        possible = parts - denials.keys
        next if possible.size > 1

        # 型付きの全枠が埋まり、そのどれにも入れない値は対象の型に属せない。
        if qualified && !Axioms::Filler.matches?(self, value, qualified.qualifier)
          type = qualified.qualifier
          next unless possible.empty? && type.is_a?(Symbol) && !disjoint_from?(value, type)

          facts = [value_evidence(id, parent, value), limit, *denials.values]
          parts.each { |rule| facts << rule.requirement(sources.fetch(rule)) }
          yield Evidence.new(:partition_exclusion, value, :not_a, type, facts)
          next
        end

        # 全枝が否定された場合も、他の枝の否定から最後の辺が必須になる。
        # 否定との衝突は通常の辺と同様に不動点で検査する。
        chosen = possible.first || parts.first
        edge = qualified ? qualified.matching_evidence(self, id, value) : value_evidence(id, parent, value)
        facts = [edge, limit, *outside]
        parts.each { |rule| facts << rule.requirement(sources.fetch(rule)) }
        facts.concat(denials.except(chosen).values)
        yield Evidence.new(:property_partition, id, chosen.prop, value, facts)
      end
    end

    def required_consequences(rules)
      return [], false if rules.empty? && @restrictions.empty?

      additions = {}
      excluded = false
      collect = lambda do |proof|
        if proof.kind == :partition_exclusion
          (@exclusions[proof.subject] ||= {})[proof.object] = proof
          excluded = true
        else
          additions[[proof.subject, proof.predicate, proof.object]] ||= proof
        end
      end
      @restrictions.each do |id, entries|
        entries.each_value { |rule, membership| each_required_value(id, rule, membership, &collect) }
      end
      @types_map.each do |id, types|
        types.each do |type|
          rules[type]&.each do |rule|
            each_required_value(id, rule, evidence(id, type), &collect)
          end
        end
        each_partition_consequence(id, &collect) unless @size_rules.empty? && !@restrictions.key?(id)
      end
      [additions.values, excluded]
    end

    # 条件から分類された概念にも、同値定義とは別に必要条件があり得る。
    def propagate_universals(ids)
      return [] if @universal_rules.empty? && @restrictions.empty?

      affected = []
      pending = []
      ids.each do |id|
        each_universal(id) { |rule, membership| pending << [id, rule, membership] }
      end
      until pending.empty?
        id, rule, membership = pending.shift
        rule.each_consequence(self, id, membership) do |proof|
          value, target = proof.subject, proof.object
          case proof.kind
          when :nested_some, :nested_all, :nested_count
            next unless add_restriction(rule.target, proof)

            pending << [value, rule.target, proof] if proof.kind == :nested_all
          when :universal_union, :universal_expression
            next unless add_expression(rule.target, proof)
          when :excluded
            excluded = (@exclusions[value] ||= {})
            next if excluded.key?(target)

            excluded[target] = proof
          else
            known = @types_map.fetch(value)
            next if known.include?(target)

            @proofs[value][target] = proof
            inherit_proof(value, target)
            @schema.ancestors_of(target).each do |ancestor|
              next unless known.add?(ancestor)

              @universal_rules[ancestor]&.each { |ax| pending << [value, ax, evidence(value, ancestor)] }
            end
          end
          affected << value
        end
      end
      affected
    end

    # この一巡では辺を固定し、所属・非所属が判明した本人と参照元を再検査する。
    def classify
      # 必要条件一つの反例で非所属を証明できる。肯定方向は従来どおり同値定義だけ。
      index = @schema.definition_index
      definitions = index.definitions
      return if definitions.empty?

      ids = @records.keys
      pending = ids
      dependents = nil
      loop do
        changed = pending.select { |id| classify_individual(id, index.candidates(@records.fetch(id), @relations)) }
        break if changed.empty?

        unless @universal_rules.empty? && @restrictions.empty?
          changed.concat(propagate_universals(changed))
          changed.uniq!
        end

        # 全員に型が付いたときは索引を作らずにもう一巡する。
        if changed.size == ids.size
          pending = ids
          next
        end

        dependents ||= index_dependents(definitions)
        if dependents == :all
          pending = ids
        else
          pending = changed.dup
          changed.each { |id| pending.concat(dependents[id]) if dependents.key?(id) }
          pending.uniq!
        end
      end
    end

    def classify_individual(id, definitions)
      known = @types_map.fetch(id)
      previous_size = known.size
      excluded = false
      definitions.each do |meta|
        name = meta.name
        next if known.include?(name)
        unless meta.satisfied?(self, id)
          next unless meta.refutable? && !disjoint_from?(id, name)
          proof = meta.refutation(self, id)
          next unless proof

          (@exclusions[id] ||= {})[name] = proof
          excluded = true
          next
        end

        premises = meta.conditions.map do |condition|
          if condition.respond_to?(:evidence)
            condition.evidence(self, id)
          else
            Evidence.new(:axiom, id, :satisfies, condition.class.name)
          end
        end
        @proofs[id][name] = Evidence.new(:inferred, id, :type, name, premises)
        inherit_proof(id, name)
        known.merge(@schema.ancestors_of(name))
      end
      excluded || known.size > previous_size
    end

    def index_dependents(definitions)
      return :all if @schema.definition_index.mixed?

      properties = Set.new
      counts = Set.new
      paths = Set.new
      expected = {}
      definitions.each do |meta|
        meta.requirements.each do |axiom|
          # 参照先への依存を宣言していない拡張公理では従来どおり全件を調べる。
          return :all unless axiom.respond_to?(:type_dependencies)

          properties.merge(axiom.type_dependencies)
          if axiom.is_a?(Axioms::HasValue) && axiom.reference
            # 逆向きの上限は、まだ辺がない候補と第三者との相異性にも依存する。
            return :all if axiom.type_dependencies.any? { |p| @schema.inverses[p] || @schema.property!(p).symmetric }

            axiom.type_dependencies.each { |prop| (expected[prop] ||= Set.new).add(axiom.reference) }
          end
          if axiom.respond_to?(:dependency_path)
            path = axiom.dependency_path
            if path.size > 1
              paths.add(path)
              inner = axiom
              while Axioms::Filler.restriction?(inner)
                counts.add(inner.prop) if inner.is_a?(Axioms::Cardinality)
                inner = inner.is_a?(Axioms::Universal) ? inner.target : Axioms::Filler.scope(inner)
              end
            end
          end
          # 上位プロパティの閉鎖候補が対象外と判明すると下位の上限も変わる。
          if axiom.is_a?(Axioms::SomeValuesFrom) || (axiom.is_a?(Axioms::Cardinality) && axiom.qualifier)
            properties.merge(@schema.super_properties_of(axiom.prop))
          end
          counts.merge(axiom.type_dependencies) if axiom.is_a?(Axioms::Cardinality)
        end
      end
      index = {}
      restricted = @universal_rules.values.flatten.map(&:prop).uniq
      properties.each do |property|
        @records.each_key do |source|
          targets = Array(property_value(source, property))
          # has_value は列挙に含まれない要求値との相異性にも依存する。
          compare = expected.key?(property)
          targets |= expected[property].filter_map { |value| registered_alias(value) } if compare
          targets.each do |target|
            next if target == source || !@records.key?(target)

            (index[target] ||= []) << source
          end
          index_differences(index, source, targets, restricted) if compare || counts.include?(property)
        end
      end
      # 中間の個体に新しい名前付きの型が付かなくても、末端の変更を起点へ伝える。
      paths.each do |path|
        @records.each_key do |source|
          current = [source]
          path.each_with_index do |prop, depth|
            # 各段で上位プロパティの閉鎖候補も対象になる。間の型が変わらなくても根まで戻す。
            current = current.flat_map do |id|
              values = Array(property_value(id, prop))
              closed_lists(id, prop) { |_, listed| values |= listed }
              values
            end.filter_map { |value| registered_alias(value) }.uniq
            break if current.empty?
            next if depth.zero?

            current.each { |id| (index[id] ||= []) << source unless id == source }
            index_differences(index, source, current, restricted) if counts.include?(prop)
          end
        end
      end
      index
    end

    # 相異性は、比較する二者の辺の先で判明した型にも依存する。
    def index_differences(index, source, targets, restricted)
      return if targets.size < 2

      @relations.inverse_functional_sources.each_value do |incoming|
        targets.each do |target|
          incoming[target]&.each_key { |id| (index[id] ||= []) << source }
        end
      end
      closures = targets.flat_map { |id| @records[id]&.closed_properties&.to_a || [] }
      (closures | restricted).each do |prop|
        targets.each do |target|
          next unless @records.key?(target)

          Array(property_value(target, prop)).each { |v| (index[v] ||= []) << source }
        end
      end
    end

    # 関係は型推論の前に確定済み。未登録の参照先に個体を生成しない。
    def infer_property_types
      return unless @schema.properties.each_value.any? { |spec| spec.domain || spec.range }

      @records.each do |source, record|
        props = record.props.keys
        inferred = inferred_properties(source)
        props |= inferred.keys unless inferred.empty?
        props.each do |prop|
          spec = @schema.property!(prop)
          next unless spec.domain || spec.range

          Array(property_value(source, prop)).each do |target|
            edge = value_evidence(source, prop, target)
            add_property_type(source, spec.domain, :domain, prop, edge) if spec.domain
            add_property_type(target, spec.range, :range, prop, edge) if spec.range && @records.key?(target)
          end
        end
      end
      @relations.unregistered_ranges.each do |edge|
        range = @schema.property!(edge.predicate).range
        add_property_type(edge.object, range, :range, edge.predicate, edge)
      end
    end

    def add_property_type(id, type, kind, prop, edge)
      return if @types_map.fetch(id).include?(type)

      @types_map[id].merge(@schema.ancestors_of(type))
      @proofs[id][type] = Evidence.new(kind, id, prop, type, [edge])
      inherit_proof(id, type)
    end

    def inherit_proof(id, child)
      @schema.concepts.fetch(child).parents.each do |parent|
        next if @proofs[id].key?(parent)

        @proofs[id][parent] = Evidence.new(:inherited, id, :type, parent, [evidence(id, child)])
        inherit_proof(id, parent)
      end
    end

    # multiple は Ruby の値の形を指定する。複数の ID から一つを勝手に選ばない。
    def check_single_values!
      return unless @schema.properties.each_value.any? { |spec| spec.multiple == false }

      @records.each_key do |id|
        inferred_properties(id).each_key do |prop|
          next unless @schema.property!(prop).multiple == false && property_value(id, prop).is_a?(Array)

          raise ProjectionError, ":#{id} の :#{prop} の推論結果が複数あります。multiple: true を指定してください"
        end
      end
    end
  end
end
