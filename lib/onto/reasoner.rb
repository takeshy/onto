# frozen_string_literal: true

module Onto
  # 1 回の推論だけで使う。祖先を含む既知の型集合に、確定した型だけを追加する。
  class Reasoner < Context
    def initialize(schema, records, different_pairs = Set.new.freeze)
      types = records.transform_values do |rec|
        rec.asserted_types.each_with_object(Set.new) do |t, set|
          set.merge(schema.ancestors_of(t))
        end
      end
      super(schema, records, types, different_pairs)
      @proofs = records.transform_values { {} }
      records.each do |id, record|
        record.asserted_types.each do |type|
          @proofs[id][type] = Evidence.new(:asserted, id, :type, type)
        end
        record.asserted_types.each { |type| inherit_proof(id, type) }
      end
    end

    def run
      infer_property_types
      loop do
        changed = false
        @types_map.each do |id, known|
          @schema.concepts.each do |name, meta|
            next if known.include?(name)
            next unless meta.satisfied?(self, id)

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
            changed = true
          end
        end
        break unless changed
      end

      check_consistency!
      check_single_values!
      @proofs.each_value(&:freeze)
      Snapshot.new(@schema, @records, @types_map, @different_pairs, proofs: @proofs.freeze, relations: @relations)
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

    def exclusion_evidence(id, forbidden)
      actual, excluded = disjoint_pair(@types_map.fetch(id), @schema.ancestors_of(forbidden))
      Evidence.new(:disjoint, actual, :disjoint_with, excluded, [evidence(id, actual)])
    end

    def difference_evidence(left, right)
      premises = []
      unless @different_pairs.include?([left, right].sort)
        a, b = disjoint_pair(@types_map.fetch(left), @types_map.fetch(right))
        premises << Evidence.new(:disjoint, a, :disjoint_with, b, [evidence(left, a), evidence(right, b)])
      end
      Evidence.new(:different, left, :different_from, right, premises)
    end

    private

    # 関係は型推論の前に確定済み。未登録の参照先に個体を生成しない。
    def infer_property_types
      @records.each do |source, record|
        (record.props.keys | inferred_properties(source).keys).each do |prop|
          spec = @schema.property!(prop)
          inverse = @schema.properties[@schema.inverses[prop]]
          next unless spec.domain || spec.range || inverse&.range

          Array(property_value(source, prop)).each do |target|
            edge = value_evidence(source, prop, target)
            add_property_type(source, spec.domain, :domain, prop, edge) if spec.domain
            add_property_type(target, spec.range, :range, prop, edge) if spec.range && @records.key?(target)
            # 未登録 ID は参照元として走査されないので、その逆辺だけここで扱う。
            if inverse&.range && !@records.key?(target)
              reverse = Evidence.new(:inverse, target, inverse.name, source, [edge])
              add_property_type(source, inverse.range, :range, inverse.name, reverse)
            end
          end
        end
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
      @types_map.each do |id, types|
        check_closures(id, errors)
        # 各集合は祖先を含むため、宣言されたペアを一度ずつ調べればよい。
        @schema.disjoint_pairs.each do |a, b|
          if types.include?(a) && types.include?(b)
            errors << ":#{id} に排他な型 :#{a} と :#{b} が共存しています。"
          end
        end
        types.each do |type|
          @schema.concepts.fetch(type).axioms.each do |ax|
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
