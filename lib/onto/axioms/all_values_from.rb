# frozen_string_literal: true

module Onto
  module Axioms
    class AllValuesFrom < Universal
      def each_violation(ctx, id)
        return if @target.is_a?(Symbol)

        each_counterexample(ctx, id) { |value, proof| yield failure(value, true), proof }
      end

      private

      def kind = :all_values_from
      def conflict_kind = :required_type_conflict
      def filler = Filler.turtle(@target)

      def matches?(ctx, value) = Filler.matches?(ctx, value, @target)
      def value_proof(ctx, value) = Filler.proof(ctx, value, @target)
      def counterexample?(ctx, value) = !counterexample_proof(ctx, value).nil?
      def counterexample_proof(ctx, value) = Filler.exclusion(ctx, value, @target)

      # 参照先に型を追加するので、矛盾は不動点での排他性・禁止条件の検査で分かる。
      def consequence(value, premises)
        return @target.imposed_on(value, premises) if Filler.restriction?(@target)
        return Evidence.new(:universal_union, value, :union, @target.names, premises) if @target.is_a?(UnionOf)

        Evidence.new(:universal_type, value, :type, @target, premises)
      end

      def failure(value, refuted)
        label = Filler.describe(Filler.key(@target))
        if Filler.restriction?(@target)
          return refuted ? "反例: :#{value} は#{label}を満たせません。" : ":#{value} が#{label}を満たすかは未確定です。"
        end
        return "反例: :#{value} は #{label} に属しません。" if refuted

        ":#{value} の #{label} への所属が未確定です。"
      end
    end
  end
end
