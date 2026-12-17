# frozen_string_literal: true

module Onto
  module Axioms
    class AllValuesFrom < Universal
      private

      def kind = :all_values_from
      def conflict_kind = :required_type_conflict
      def filler = ":#{@target}"

      def matches?(ctx, value) = ctx.instance_of?(value, @target)
      def value_proof(ctx, value) = ctx.evidence(value, @target)
      def counterexample?(ctx, value) = ctx.disjoint_from?(value, @target)
      def counterexample_proof(ctx, value) = ctx.exclusion_evidence(value, @target)

      # 参照先に型を追加するので、矛盾は不動点での排他性・禁止条件の検査で分かる。
      def consequence(value, premises)
        Evidence.new(:universal_type, value, :type, @target, premises)
      end

      def failure(value, refuted)
        return "反例: :#{value} は :#{@target} に属しません。" if refuted

        ":#{value} の :#{@target} への所属が未確定です。"
      end
    end
  end
end
