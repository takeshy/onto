# frozen_string_literal: true

module Onto
  module Axioms
    class UnionOf < CompoundExpression
      # (A ∧ C) ∨ (B ∧ ¬C) は A と B が分かれば成立する。C の真偽は決めない。
      def case_split(&known)
        @splits.find { |required| required.all?(&known) }
      end

      def satisfied?(ctx, id)
        !source(ctx, id).nil?
      end

      def evidence(ctx, id, except: nil)
        facts = source(ctx, id, except: except)
        Evidence.new(:union_of, id, :type, @keys, facts) if facts
      end

      def each_violation(ctx, id)
        proof = Filler.exclusion(ctx, id, self)
        return unless proof

        yield "反例: :#{id} は和集合の候補 #{@keys.map { |key| Filler.operand(key) }.join('、')} のどれにも属せません。", proof
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        errors = contradictions(ctx, id)
        return errors unless errors.empty?

        @names.map do |name|
          label = Filler.describe(Filler.key(name))
          Filler.exclusion(ctx, id, name) ? "#{label} は候補から除外されます。" : "#{label} への所属は未確定です。"
        end
      end

      def exclusion(ctx, id)
        facts = @names.map do |part|
          proof = Filler.exclusion(ctx, id, part)
          return unless proof

          proof
        end
        Evidence.new(:not_union, id, :not_a, @keys, facts)
      end

      private

      def kind = :union_of
      def owl_predicate = "unionOf"

      # 補集合の対は定義時に一度だけ探す。個体ごとの判定では残りの条件だけを調べる。
      def build_key
        super
        branches = @names.map { |part| part.is_a?(IntersectionOf) ? part.names : [part] }
        index = Hash.new { |h, key| h[key] = [] }
        branches.each { |terms| terms.each { |term| index[Filler.key(term)] << [terms, term] } }
        @splits = []
        branches.each do |terms|
          terms.grep(ComplementOf).each do |negated|
            index[Filler.key(negated.name)].each do |other, term|
              next if terms.equal?(other)

              @splits << ((terms - [negated]) | (other - [term])).freeze
            end
          end
        end
        @splits.freeze
      end

      def source(ctx, id, except: nil)
        member = @names.find { |name| Filler.matches?(ctx, id, name) }
        return [Filler.proof(ctx, id, member)] if member

        if (required = case_split { |term| Filler.matches?(ctx, id, term) })
          facts = required.map { |term| Filler.proof(ctx, id, term) }
          return [Evidence.new(:case_split, id, :satisfies, schema_key, facts)]
        end

        # より狭い和集合への所属だけで、どの枝かを決めずに証明できる。
        ctx.each_union(id, except: except) do |rule, proof|
          outside = rule.names.reject { |name| Filler.covers?(ctx.schema, self, name) }
          next if outside.size == rule.names.size
          # 複合式の非所属はこの和集合への所属を再び問い合わせる場合がある。
          next unless outside.all? { |name| name.is_a?(Symbol) && ctx.disjoint_from?(id, name) }

          return [proof, *outside.map { |name| ctx.exclusion_evidence(id, name) }]
        end
        nil
      end

      def refutation(ctx, id, owner)
        proof = exclusion(ctx, id)
        Evidence.new(:union_excluded, id, :not_a, owner, proof.premises) if proof
      end

      public def require_true(ctx, id, membership, &block)
        return if @names.any? { |part| Filler.matches?(ctx, id, part) }

        excluded, possible = @names.partition { |part| Filler.exclusion(ctx, id, part) }
        return if possible.empty?

        facts = [membership, *excluded.map { |part| Filler.exclusion(ctx, id, part) }]
        if possible.one?
          impose(ctx, id, possible.first, :type, :union_member, facts, &block)
          return
        end

        # 複合式の候補でも全ての枝に共通する所属・非所属だけを伝える。
        if possible.all?(Symbol)
          common = possible.map { |name| ctx.schema.ancestors_of(name) }.reduce(:&)
          forbidden = possible.flat_map { |name| disjoint_targets(ctx.schema, name).to_a }.uniq
        else
          common = ctx.schema.concepts.keys.select do |name|
            possible.all? { |part| Filler.covers?(ctx.schema, name, part) }
          end
          forbidden = ctx.schema.concepts.keys
        end
        common.each { |name| impose(ctx, id, name, :type, :union_ancestor, facts, &block) }
        forbidden.each do |name|
          next unless possible.all? { |part| Filler.disjoint?(ctx.schema, part, name) }

          impose(ctx, id, name, :not_a, :union_disjoint, facts, &block)
        end
      end

      def disjoint_targets(schema, name)
        ancestors = schema.ancestors_of(name)
        schema.disjoint_pairs.each_with_object(Set.new) do |(left, right), targets|
          targets << right if ancestors.include?(left)
          targets << left if ancestors.include?(right)
        end
      end

      public def require_false(ctx, id, facts, &block)
        @names.each { |part| impose(ctx, id, part, :not_a, :union_branch_excluded, facts, &block) }
      end
    end
  end
end
