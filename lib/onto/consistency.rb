# frozen_string_literal: true

module Onto
  # 不動点でだけ検査する。未確定の条件や、まだ列挙されていない値は反例にならない。
  module Consistency
    private

    def check_consistency!(has_closures)
      conflicts = @relations.negatives.conflicts.dup
      check_identities(conflicts)
      functional = @schema.properties.values.select { |p| p.literal? && p.functional }
      @types_map.each do |id, types|
        initial = conflicts.size
        functional.each do |spec|
          values = Array(property_value(id, spec.name)).uniq
          next unless values.size > 1

          facts = [Evidence.new(:functional, id, spec.name, 1)]
          values.each { |value| facts << value_evidence(id, spec.name, value) }
          message = ":#{id} の :#{spec.name} は functional ですが、異なる値 #{values.inspect} があります。"
          conflicts << Conflict.build(:functional, id, message, facts)
        end
        check_closures(id, conflicts) if has_closures
        check_single_requirements(id, conflicts) unless @size_rules.empty? && !@restrictions.key?(id)
        @expressions[id]&.each_value do |rule, proof|
          check_requirement(id, rule, proof, conflicts)
        end
        @restrictions[id]&.each_value do |rule, proof|
          check_requirement(id, rule, proof, conflicts)
        end
        # 型集合は祖先を含むので宣言されたペアを一度ずつ調べる。
        @schema.each_disjoint_pair_for(types) do |a, b|
          next unless types.include?(a) && types.include?(b)

          facts = [Evidence.new(:disjoint, a, :disjoint_with, b), evidence(id, a), evidence(id, b)]
          conflicts << Conflict.build(:disjoint, id, ":#{id} に排他な型 :#{a} と :#{b} が共存しています。", facts)
        end
        types.each do |type|
          if (proof = @exclusions[id]&.fetch(type, nil))
            message = ":#{id} が :#{type} に属することと矛盾します。#{proof.label}"
            conflicts << Conflict.build(:exclusion, id, message, [evidence(id, type), proof])
          end
          meta = @schema.concepts.fetch(type)
          meta.requirements.each do |rule|
            check_requirement(id, rule, evidence(id, type), conflicts, meta)
          end
        end
        next unless conflicts.size == initial

        types.each do |type|
          reason = @schema.taxonomy.explain_unsatisfiable(type)
          next unless reason

          facts = [evidence(id, type), Evidence.new(:reason, type, :empty, reason)]
          conflicts << Conflict.build(:empty_class, id, ":#{id} は空の概念 :#{type} に属せません。#{reason}", facts)
        end
      end
      raise InconsistencyError.new(conflicts: conflicts) unless conflicts.empty?
    end

    def check_single_requirements(id, conflicts)
      proofs = {}
      each_size_rule(id) { |rule, proof| proofs[rule] = proof }
      return if proofs.size < 2

      pair = ObjectBounds.incompatible_pair(@schema, @schema.taxonomy, proofs.keys)
      return unless pair

      a, b, prop, limit = pair
      bound = if limit.is_a?(Array)
                Evidence.new(limit.first, id, limit.last, 1)
              else
                limit.requirement(proofs.fetch(limit))
              end
      facts = [bound, a.requirement(proofs.fetch(a)), b.requirement(proofs.fetch(b))]
      conflicts << Conflict.build(:single_target, id, ObjectBounds.describe(a, b, prop), facts)
    end

    def check_identities(conflicts)
      @different_pairs.each do |left, right|
        next unless same_as?(left, right)

        message = ":#{left} と :#{right} は別個体と明示されていますが、同一個体です。"
        facts = [identity_evidence(left, right), difference_evidence(left, right)]
        conflicts << Conflict.build(:identity, left, message, facts)
      end
      @count_differences.each do |(left, right), proof|
        next unless same_as?(left, right)

        message = ":#{left} と :#{right} の同一性は必要な個数と矛盾します。"
        conflicts << Conflict.build(:identity, left, message, [identity_evidence(left, right), proof])
      end
    end

    def check_closures(id, conflicts)
      record = @records.fetch(id)
      check_closed_minima(id, record, conflicts) unless @size_rules.empty? && !@restrictions.key?(id)
      inferred_properties(id).each do |prop, values|
        next unless record.closed?(prop)

        listed = Array(record.props[prop]).uniq
        values.each do |value|
          facts = [closure_evidence(id, prop), value_evidence(id, prop, value)]
          outside = listed.all? do |candidate|
            difference = difference_evidence(value, candidate)
            next false unless difference

            facts << value_evidence(id, prop, candidate) << difference
            true
          end
          next unless outside

          message = ":#{id} の :#{prop} は閉鎖済みで、推論された :#{value} を含められません。"
          conflicts << Conflict.build(:closure, id, message, facts)
        end
      end
    end

    def check_closed_minima(id, record, conflicts)
      record.closed_properties.each do |prop|
        count = Array(record.props[prop]).uniq.size
        each_closed_bound(id, prop, count, nil) do |limit, values|
          proof = disjoint_minimum(id, prop, values.size + 1)
          next unless proof

          conflicts << Conflict.build(:closure, id, "#{proof.label} #{limit.label}", [proof, limit])
        end
      end
    end

    def check_requirement(id, rule, membership, conflicts, meta = nil)
      each_violation(rule, id) do |message, proof|
        prefix = meta ? ":#{id} (:#{meta.name}) の " : ":#{id} の制約違反: "
        required = rule.is_a?(Axioms::Contradictions) ? rule.requirement_evidence(membership, meta) : membership
        conflicts << Conflict.build(:requirement, id, prefix + message, [required, proof])
      end
    end

    def each_violation(rule, id, &block)
      if rule.respond_to?(:each_violation)
        rule.each_violation(self, id, &block)
      elsif rule.respond_to?(:contradictions)
        # 文字列のみを返す既存の拡張公理も引き続き検査する。
        rule.contradictions(self, id).each do |message|
          yield message, Evidence.new(:reason, id, :contradiction, message.dup.freeze)
        end
      end
    end
  end
end
