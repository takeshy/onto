# frozen_string_literal: true

module Onto
  module Distinctness
    def different?(left, right)
      !difference_evidence(left, right).nil?
    end

    def difference_evidence(left, right)
      direct = direct_difference(left, right)
      return direct if direct || left == right
      unless @records.key?(left) && @records.key?(right)
        a, b = registered_alias(left), registered_alias(right)
        return unless a && b

        proof = difference_evidence(a, b)
        return unless proof

        facts = [proof]
        facts << identity_evidence(left, a) if a != left
        facts << identity_evidence(right, b) if b != right
        return Evidence.new(:different_alias, left, :different_from, right, facts)
      end

      unless @universal_rules.empty? && @restrictions.empty?
        conflict = universal_conflict(left, right) || universal_conflict(right, left)
        return Evidence.new(:different, left, :different_from, right, [conflict]) if conflict
      end
      return if @records[left].closed_properties.empty? && @records[right].closed_properties.empty?

      conflict = coincidence_conflict([left, right])
      Evidence.new(:different, left, :different_from, right, [conflict]) if conflict
    end

    # 全候補が同一なら、どの候補の辺も同じ閉鎖を満たす必要がある。
    # 仮定から得た同一性を他の問い合わせの事実としては使わない。
    def coincidence_conflict(ids)
      ids.each do |owner|
        record = @records[owner]
        next unless record

        record.closed_properties.each do |prop|
          listed = Array(record.props[prop]).uniq
          edges = {}
          ids.each do |id|
            next unless @records.key?(id)

            Array(property_value(id, prop)).each { |v| edges[v] ||= id }
          end
          reasons = closure_conflict(ids, prop, listed, edges)
          next unless reasons

          premises = [Evidence.new(:closed, owner, prop, true), *reasons]
          return Evidence.new(:closure_conflict, owner, prop, ids.dup.freeze, premises)
        end
      end
      nil
    end

    # 入れ子の上限を反証するための相異性が、元の二者の相異性に依存することがある。
    # 問い合わせの経路だけを複製側に保持し、同じ組を自分自身の証拠にしない。
    protected def nested_conflict(rule, owner, membership, other)
      key = [owner, other, rule]
      return if @conflict_path&.include?(key)

      @conflict_path = [*@conflict_path, key]
      rule.conflict_with(self, owner, membership, other)
    end

    private

    # 一方の全称制約に対してもう一方が反例を持つなら、両者は別個体。
    def universal_conflict(owner, other)
      each_universal(owner) do |rule, membership|
        proof = if Axioms::Filler.restriction?(rule.target)
                  dup.nested_conflict(rule, owner, membership, other)
                else
                  rule.conflict_with(self, owner, membership, other)
                end
        return proof if proof
      end
      nil
    end

    def known_difference(left, right)
      pair = [left, right].sort
      return Evidence.new(:different, left, :different_from, right) if @different_pairs.include?(pair)

      @count_differences[pair]
    end

    # 閉鎖の検査からさらに閉鎖をたどらない。自己参照や循環でも停止する。
    def direct_difference(left, right)
      return if left == right

      basic_difference(left, right) || inverse_difference(left, right)
    end

    def inverse_difference(left, right)
      @relations.inverse_functional_sources.each do |prop, incoming|
        next unless incoming.key?(left) && incoming.key?(right)

        incoming[left].each do |a, edge|
          incoming[right].each do |b, other|
            # 始点の相異性は直接の証拠だけを使い、自己参照や循環で同じ仮定に戻らない。
            difference = basic_difference(a, b)
            next unless difference

            return Evidence.new(:inverse_difference, left, prop, right, [edge, other, difference])
          end
        end
      end
      nil
    end

    def basic_difference(left, right)
      return if left == right
      proof = known_difference(left, right)
      return proof if proof
      proof = @relations.negatives.difference(left, right)
      return proof if proof

      unless @identity.empty? || (@different_pairs.empty? && @count_differences.empty?)
        @identity.members(left).each do |a|
          @identity.members(right).each do |b|
            proof = known_difference(a, b)
            next unless proof

            facts = [proof]
            facts << identity_evidence(left, a) if a != left
            facts << identity_evidence(right, b) if b != right
            return Evidence.new(:different_alias, left, :different_from, right, facts)
          end
        end
      end

      lt, rt = @types_map[left], @types_map[right]
      return unless lt && rt

      a, b = disjoint_pair(lt, rt)
      if a
        premises = [Evidence.new(:disjoint, a, :disjoint_with, b, [evidence(left, a), evidence(right, b)])]
      elsif (type = excluded_type(left, rt))
        premises = [exclusion_proof(left, type), evidence(right, type)]
      elsif (type = excluded_type(right, lt))
        premises = [exclusion_proof(right, type), evidence(left, type)]
      else
        return
      end
      Evidence.new(:different, left, :different_from, right, premises)
    end

    def closure_conflict(ids, prop, listed, edges)
      edges.each do |value, source|
        next if listed.include?(value)

        # 空の閉鎖では、辺が一つあるだけで矛盾する。
        proofs = listed.filter_map { |candidate| direct_difference(value, candidate) }
        return [relation_evidence(source, prop, value), *proofs] if proofs.size == listed.size
      end
      return unless edges.size > 1 && (listed.one? || (listed - ids).empty?)

      # 仮定によって閉鎖の全候補が一つにまとまる場合も、行き先は同一。
      forced = edges.keys
      forced |= ids if forced.intersect?(ids)
      forced.combination(2) do |a, b|
        proof = direct_difference(a, b)
        next unless proof

        return [*edges.map { |v, id| relation_evidence(id, prop, v) }, proof]
      end
      nil
    end
  end
end
