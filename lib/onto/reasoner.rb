# frozen_string_literal: true

module Onto
  # 1 回の推論だけで使う。祖先を含む既知の型集合に、確定した型だけを追加する。
  class Reasoner < Context
    def initialize(schema, records, different_pairs = Set.new.freeze, asserted_identity_pairs: Set.new.freeze)
      types = records.transform_values do |rec|
        rec.asserted_types.each_with_object(Set.new) do |t, set|
          set.merge(schema.ancestors_of(t))
        end
      end
      super(schema, records, types, different_pairs, exclusions: {}, identity: Identity.new(asserted_identity_pairs),
            count_differences: {}, unions: {}, restrictions: {})
      @proofs = records.transform_values { {} }
      records.each do |id, record|
        record.asserted_types.each do |type|
          @proofs[id][type] = Evidence.new(:asserted, id, :type, type)
        end
        record.asserted_types.each { |type| inherit_proof(id, type) }
      end
    end

    def run
      share_types
      value_rules = {}
      required_domains = {}
      expressions = []
      has_singles = false
      bounds = {}
      has_closures = @records.each_value.any? { |record| !record.closed_properties.empty? }
      @schema.concepts.each do |type, meta|
        meta.requirements.grep(Axioms::ClassExpression).each { |rule| expressions << [meta, rule] }
        rules = meta.requirements.grep(Axioms::HasValue)
        data = meta.requirements.grep(Axioms::DataValuesFrom).select(&:some?)
        rules.concat(data)
        some = meta.requirements.grep(Axioms::SomeValuesFrom)
        counts = meta.requirements.grep(Axioms::Cardinality)
        with_domain = (data + some + counts.select(&:requires_value?)).select { |rule| @schema.property!(rule.prop).domain }
        required_domains[type] = with_domain unless with_domain.empty?
        value_rules[type] = rules unless rules.empty?
        has_singles ||= counts.any? { |rule| rule.respond_to?(:maximum) && rule.maximum == 1 }
        active = counts.select { |rule| rule.qualifier || (has_closures && rule.requires_value?) }
        active.concat(some) if has_closures
        bounds[type] = active unless active.empty?
      end
      required = value_rules.empty? ? [] : required_values(value_rules)
      refresh = !required.empty?
      loop do
        # 新しい値は関係の推論、domain/range、全称制約や別の同値定義へ波及する。
        @relations = Relations.new(@schema, @records, required: required, identity: @identity) if refresh
        infer_property_types
        propagate_universals(@records.each_key)
        classify
        expression_added = propagate_expressions(expressions)
        domain_added = infer_required_domains(required_domains)
        counted = propagate_bounds(bounds)
        merged = infer_identity(has_singles)
        shared = share_types
        additions = value_rules.empty? ? [] : required_values(value_rules)
        refresh = merged || counted || !additions.empty?
        break unless refresh || shared || domain_added || expression_added

        required.concat(additions)
      end
      check_consistency!
      check_single_values!
      @exclusions.each_value(&:freeze)
      @exclusions.freeze
      @unions.each_value(&:freeze)
      @unions.freeze
      @restrictions.each_value(&:freeze)
      @restrictions.freeze
      @proofs.each_value(&:freeze)
      Snapshot.new(@schema, @records, @types_map, @different_pairs, proofs: @proofs.freeze,
                   relations: @relations, exclusions: @exclusions, identity: @identity,
                   count_differences: @count_differences.freeze, unions: @unions, restrictions: @restrictions)
    end

    def evidence(id, type)
      @proofs.fetch(id).fetch(type)
    end

    def value_evidence(id, prop, value, premises = [])
      derived = @relations.proof(id, prop, value)
      return derived if derived && premises.empty?

      premises = [derived, *premises] if derived
      Evidence.new(:value, id, prop, value, premises)
    end

    private

    def propagate_expressions(expressions)
      return false if expressions.empty? && @unions.empty?

      changed = false
      apply = lambda do |proof|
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
      @unions.each do |id, requirements|
        requirements.each_value { |rule, proof| rule.require_true(self, id, proof, &apply) }
      end
      unless expressions.empty?
        @types_map.each_key do |id|
          expressions.each { |meta, rule| rule.each_consequence(self, id, meta, &apply) }
        end
      end
      changed
    end

    def add_union(rule, proof)
      requirements = (@unions[proof.subject] ||= {})
      return false if requirements.key?(rule.names)

      requirements[rule.names] = [rule, proof].freeze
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
    def infer_required_domains(rules)
      return false if rules.empty? && @restrictions.empty?

      changed = false
      @types_map.each do |id, types|
        @restrictions[id]&.each_value do |rule, proof|
          next unless rule.is_a?(Axioms::SomeValuesFrom) || (rule.is_a?(Axioms::Cardinality) && rule.requires_value?)

          domain = @schema.property!(rule.prop).domain
          next unless domain && !types.include?(domain)

          add_property_type(id, domain, :domain, rule.prop, proof)
          changed = true
        end
        types.to_a.each do |type|
          rules[type]&.each do |rule|
            domain = @schema.property!(rule.prop).domain
            next if types.include?(domain)

            add_property_type(id, domain, :domain, rule.prop, rule.requirement(evidence(id, type)))
            changed = true
          end
        end
      end
      changed
    end

    def each_bound(counts)
      @types_map.each do |id, types|
        # 自己参照で新たに得た制約は次の反復で調べる。
        @restrictions[id]&.values&.each do |rule, proof|
          yield id, rule, proof if Axioms::Filler.counted?(rule)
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
          when :nested_some, :nested_all, :nested_count
            next unless add_restriction(scope, proof)
          when :universal_union
            next unless add_union(scope, proof)
          when :required_union
            next unless add_union(rule.required, proof)
          when :count_union
            next unless add_union(rule.qualifier, proof)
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

    # 大域的な functional と、個体の型や閉鎖から判明した上限 1 を検査する。
    def infer_identity(has_singles)
      changed = false
      @relations.functional_groups.each do |edges|
        first = edges.first
        limit = Evidence.new(:functional, first.subject, first.predicate, 1)
        changed = true if identify_targets(edges, limit)
      end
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
          @unions[id]&.each { |names, entry| choices[names] ||= entry }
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
          choices.each do |names, (rule, proof)|
            next if @unions[id]&.key?(names)

            facts = [identity_evidence(id, proof.subject), proof]
            add_union(rule, Evidence.new(:same_union, id, :union, names, facts))
            changed = true
          end
          restrictions.each do |key, (rule, proof)|
            next if @restrictions[id]&.key?(key)

            facts = [identity_evidence(id, proof.subject), proof]
            kind = case rule
                   when Axioms::Universal then :same_all
                   when Axioms::Cardinality then :same_count
                   else :same_some
                   end
            add_restriction(rule, Evidence.new(kind, id, rule.prop, proof.object, facts))
            changed = true
          end
        end
      end
      changed
    end

    def required_values(rules)
      additions = {}
      @types_map.each do |id, types|
        types.each do |type|
          rules[type]&.each do |rule|
            proof = rule.required_value(self, id, evidence(id, type))
            additions[[id, proof.predicate, proof.object]] ||= proof if proof
          end
        end
      end
      additions.values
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
          when :universal_union
            next unless add_union(rule.target, proof)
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
      definitions = @schema.concepts.values.select { |meta| !meta.axioms.empty? || meta.refutable? }
      return if definitions.empty?

      ids = @records.keys
      pending = ids
      dependents = nil
      loop do
        changed = pending.select { |id| classify_individual(id, definitions) }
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
            axiom.type_dependencies.each { |prop| (expected[prop] ||= Set.new).add(axiom.reference) }
          end
          if axiom.respond_to?(:dependency_path)
            path = axiom.dependency_path
            if path.size > 1
              # 内側の存在・個数条件も、上位プロパティの閉鎖で反証され得る。
              @schema.super_properties_of(path.last).each { |prop| paths.add([*path[0...-1], prop]) }
              leaf = axiom
              while leaf.is_a?(Axioms::SomeValuesFrom) || leaf.is_a?(Axioms::Universal)
                leaf = leaf.is_a?(Axioms::SomeValuesFrom) ? leaf.required : leaf.target
              end
              counts.add(leaf.prop) if leaf.is_a?(Axioms::Cardinality) && leaf.requires_value?
            end
          end
          # 上位プロパティの閉鎖候補が対象外と判明すると下位の上限も変わる。
          if axiom.is_a?(Axioms::SomeValuesFrom) || (axiom.is_a?(Axioms::Cardinality) && axiom.qualifier)
            properties.merge(@schema.super_properties_of(axiom.prop))
          end
          if axiom.is_a?(Axioms::MinCardinality) || axiom.is_a?(Axioms::ExactCardinality)
            counts.merge(axiom.type_dependencies)
          end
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
            current = current.flat_map { |id| Array(property_value(id, prop)) }.uniq.select { |id| @records.key?(id) }
            break if current.empty?
            next if depth.zero?

            current.each { |id| (index[id] ||= []) << source unless id == source }
            index_differences(index, source, current, restricted) if depth == path.size - 1 && counts.include?(prop)
          end
        end
      end
      index
    end

    # 相異性は、比較する二者の辺の先で判明した型にも依存する。
    def index_differences(index, source, targets, restricted)
      return if targets.size < 2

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
      @records.each do |source, record|
        (record.props.keys | inferred_properties(source).keys).each do |prop|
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

    def check_closures(id, errors)
      record = @records.fetch(id)
      inferred_properties(id).each do |prop, values|
        next unless record.closed?(prop)

        listed = Array(record.props[prop])
        values.each do |value|
          next unless listed.all? { |candidate| different?(value, candidate) }

          errors << ":#{id} の :#{prop} は閉鎖済みで、推論された :#{value} を含められません。"
        end
      end
    end

    def check_consistency!
      errors = []
      @different_pairs.each do |left, right|
        next unless same_as?(left, right)

        errors << ":#{left} と :#{right} は別個体と明示されていますが、同一個体です。"
      end
      @count_differences.each_key do |left, right|
        errors << ":#{left} と :#{right} の同一性は必要な個数と矛盾します。" if same_as?(left, right)
      end
      @types_map.each do |id, types|
        check_closures(id, errors)
        @restrictions[id]&.each_value do |rule, _|
          rule.contradictions(self, id).each { |msg| errors << ":#{id} の制約違反: #{msg}" }
        end
        # 各集合は祖先を含むため、宣言されたペアを一度ずつ調べればよい。
        @schema.disjoint_pairs.each do |a, b|
          if types.include?(a) && types.include?(b)
            errors << ":#{id} に排他な型 :#{a} と :#{b} が共存しています。"
          end
        end
        types.each do |type|
          if (proof = @exclusions[id]&.fetch(type, nil))
            errors << ":#{id} が :#{type} に属することと矛盾します。#{proof.label}"
          end
          @schema.concepts.fetch(type).requirements.each do |ax|
            next unless ax.respond_to?(:contradictions)

            ax.contradictions(self, id).each { |msg| errors << ":#{id} (:#{type}) の #{msg}" }
          end
        end
      end
      raise InconsistencyError, errors.join("\n") unless errors.empty?
    end

    # multiple は Ruby の値の形を指定する。複数の ID から一つを勝手に選ばない。
    def check_single_values!
      @records.each_key do |id|
        inferred_properties(id).each_key do |prop|
          next unless @schema.property!(prop).multiple == false && property_value(id, prop).is_a?(Array)

          raise ArgumentError, ":#{id} の :#{prop} の推論結果が複数あります。multiple: true を指定してください"
        end
      end
    end
  end
end
