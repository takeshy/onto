# frozen_string_literal: true

module Onto
  module Axioms
    class ClassExpression
      include Contradictions

      def type_dependencies = []

      # 全称・存在・個数制約から課される匿名式の根拠。既存の和集合の形式も維持する。
      def imposed_on(value, facts, source)
        if is_a?(UnionOf)
          Evidence.new(:"#{source}_union", value, :union, keys, facts)
        elsif source != :universal && is_a?(ComplementOf) && name.is_a?(Symbol)
          Evidence.new(:"#{source}_exclusion", value, :not_a, name, facts)
        else
          Evidence.new(:"#{source}_expression", value, :satisfies, schema_key, facts)
        end
      end

      # 所属からは必要条件を、必要条件への反例からは非所属を導く。
      def each_consequence(ctx, id, meta, &block)
        if ctx.instance_of?(id, meta.name)
          require_true(ctx, id, ctx.evidence(id, meta.name), &block)
          return
        end

        unless ctx.disjoint_from?(id, meta.name)
          negative = refutation(ctx, id, meta.name)
          yield negative if negative
          return
        end

        # C ≡ P ∧ E のとき、¬C だけでは ¬E と言えない。P の証拠も必要。
        return unless meta.axioms.include?(self)

        others = meta.conditions.reject { |condition| condition.equal?(self) }
        return unless others.all? { |condition| condition.satisfied?(ctx, id) }

        facts = [ctx.exclusion_evidence(id, meta.name)]
        others.each do |condition|
          facts << if condition.respond_to?(:evidence)
                     condition.evidence(ctx, id)
                   else
                     Evidence.new(:axiom, id, :satisfies, condition.class.name)
                   end
        end
        require_false(ctx, id, facts, &block)
      end

      def to_mermaid_lines(ctx, id, target)
        proof = evidence(ctx, id, except: target)
        messages = proof ? [proof.label, *proof.premises.map(&:label)] : explain_failure(ctx, id)
        messages.map { |message| %Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(message)}"| c_#{target}) }
      end

      private

      # 複合式は匿名のまま保持する。和集合の枝や積集合の否定を早まって選ばない。
      def impose(ctx, id, part, predicate, kind, facts)
        if part.is_a?(Symbol)
          known = predicate == :type ? ctx.instance_of?(id, part) : ctx.disjoint_from?(id, part)
          yield Evidence.new(kind, id, predicate, part, facts) unless known
        elsif Filler.condition?(part)
          rule = predicate == :type ? part : DeniedRestriction.new(part)
          yield Evidence.new(:expression_required, id, :satisfies, rule.schema_key, facts), rule
        else
          rule = predicate == :type ? part : ComplementOf.new(part)
          return if ctx.expression_evidence(id, rule.schema_key)

          yield Evidence.new(:expression_required, id, :satisfies, rule.schema_key, facts), rule
        end
      end
    end

    class CompoundExpression < ClassExpression
      attr_reader :names, :keys, :schema_key

      def initialize(*parts)
        # 順序・重複と同じ演算の括り方に依存しない、凍結した構造を使う。
        parts = parts.map { |part| Filler.operand_type(part) }.uniq { |part| Filler.key(part) }
        raise ArgumentError, "#{kind} には異なる条件が 2 個以上必要です" if parts.size < 2

        parts = parts.flat_map { |part| part.is_a?(self.class) ? part.names : [part] }.uniq { |part| Filler.key(part) }
        @names = parts.sort_by { |part| part.is_a?(Symbol) ? [0, part.to_s] : [1, part.schema_key.inspect] }.freeze
        build_key
        freeze unless Filler.mixed?(self)
      end

      def validate!(schema)
        @names.each { |part| Filler.validate!(schema, part) }
        build_key unless frozen?
        freeze
      end

      private def build_key
        @keys = @names.map { |part| Filler.key(part) }.freeze
        @schema_key = [kind, @keys].freeze
      end

      def to_turtle_expr
        "[ a owl:Class ; owl:#{owl_predicate} ( #{@names.map { |part| Filler.turtle(part) }.join(' ')} ) ]"
      end
    end
  end
end
