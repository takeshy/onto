# frozen_string_literal: true

module Onto
  module Axioms
    class AllValuesFromNot < Universal
      alias forbidden target

      # 未閉鎖でも、すでに所属する概念の禁止条件に反する値は矛盾する。
      def each_violation(ctx, id)
        each_counterexample(ctx, id) do |v, proof|
          yield ":#{@prop} の値 :#{v} が禁止された :#{@target} に属します。", proof
        end
      end

      private

      def kind = :all_values_from_not
      def conflict_kind = :universal_conflict
      def filler = "[ a owl:Class ; owl:complementOf :#{@target} ]"

      def matches?(ctx, value) = ctx.disjoint_from?(value, @target)
      def value_proof(ctx, value) = ctx.exclusion_evidence(value, @target)
      def counterexample?(ctx, value) = ctx.instance_of?(value, @target)
      def counterexample_proof(ctx, value)
        ctx.evidence(value, @target) if counterexample?(ctx, value)
      end

      def consequence(value, premises)
        Evidence.new(:excluded, value, :not_a, @target, premises)
      end

      def failure(value, refuted)
        return "反例: :#{value} は :#{@target} に属します。" if refuted

        ":#{value} と :#{@target} の排他性が未確定です。"
      end
    end
  end
end
