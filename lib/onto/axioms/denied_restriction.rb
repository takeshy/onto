# frozen_string_literal: true

module Onto
  module Axioms
    # 個数の上限から判明した、匿名の制約への非所属。名前付きの型は作らない。
    class DeniedRestriction
      include Contradictions

      attr_reader :original, :prop, :schema_key

      def initialize(original)
        @original = original
        @prop = original.prop
        @schema_key = [:not_restriction, original.schema_key].freeze
        freeze
      end

      def imposed_on(value, facts)
        Evidence.new(:denied_restriction, value, @prop, original.schema_key, facts)
      end

      # 全称条件の反例を探すときは、この否定自体が存在条件の対象になる。
      def satisfied?(ctx, id) = !evidence(ctx, id).nil?
      def evidence(ctx, id) = original.refutation(ctx, id)

      def refutation(ctx, id)
        original.evidence(ctx, id) if original.satisfied?(ctx, id)
      end

      def each_violation(ctx, id)
        proof = refutation(ctx, id)
        yield "反例: :#{id} は除外された#{Filler.describe(original.schema_key)}を満たします。", proof if proof
      end

      def each_consequence(ctx, id, denial)
        facts = [denial]
        rule = case original
               when SomeValuesFrom
                 # 存在の否定は、条件に合う値が一つもないという制約。
                 no_witness(original.required)
               when Universal
                 # 全称の否定には反例の存在が必要。参照先の ID は仮定しない。
                 SomeValuesFrom.new(prop, opposite(original.scope))
               when MinCardinality
                 return if original.minimum.zero?

                 MaxCardinality.new(prop, original.minimum - 1, **options)
               when MaxCardinality
                 MinCardinality.new(prop, original.maximum + 1, **options)
               when ExactCardinality
                 outside_exact(ctx, id, facts)
               end
        yield rule.imposed_on(id, facts), rule if rule
      end

      private

      def options
        original.qualifier ? { is_a: original.qualifier } : {}
      end

      def no_witness(target)
        return MaxCardinality.new(prop, 0, is_a: target) if Filler.restriction?(target)
        return AllValuesFromNot.new(prop, target) if target.is_a?(Symbol)

        AllValuesFrom.new(prop, opposite(target))
      end

      def opposite(target)
        case target
        when ComplementOf
          # has_value とデータ範囲は直接 is_a: に渡せないため、二重否定の式として伝える。
          if target.name.is_a?(HasValue) || target.name.is_a?(DataValuesFrom) || target.name.is_a?(DataCardinality)
            ComplementOf.new(target).freeze
          else
            target.name
          end
        when DeniedRestriction then target.original
        when Symbol, ClassExpression then ComplementOf.new(target)
        else DeniedRestriction.new(target)
        end
      end

      # 「ちょうど n ではない」だけでは上下のどちらにも絞れない。
      def outside_exact(ctx, id, facts)
        n = original.minimum
        lower = MinCardinality.new(prop, n, **options)
        upper = MaxCardinality.new(prop, n, **options)
        if lower.satisfied?(ctx, id)
          facts << lower.evidence(ctx, id)
          MinCardinality.new(prop, n + 1, **options)
        elsif upper.satisfied?(ctx, id)
          facts << upper.evidence(ctx, id)
          MaxCardinality.new(prop, n - 1, **options)
        end
      end
    end
  end
end
