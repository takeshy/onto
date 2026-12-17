# frozen_string_literal: true

module Onto
  module Axioms
    class ClassExpression
      include Contradictions

      def type_dependencies = []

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
    end
  end
end
