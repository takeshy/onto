# frozen_string_literal: true

module Onto
  module Axioms
    # 各公理で反例と説明を一緒に列挙し、従来の文字列の配列も同じ判定から作る。
    module Contradictions
      def requirement_evidence(membership, meta)
        source = if meta
                   meta.axioms.include?(self) ? :equivalent_to : :sub_class_of
                 else
                   :nested
                 end
        Evidence.new(:requirement, membership.subject, source, schema_key.freeze, [membership])
      end

      def contradictions(ctx, id)
        messages = []
        each_violation(ctx, id) { |message, _| messages << message }
        messages
      end
    end
  end
end
