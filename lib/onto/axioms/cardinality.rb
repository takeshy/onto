# frozen_string_literal: true

module Onto
  module Axioms
    # 個数制約の対象はプロパティの全値、または指定した条件を満たす参照先。
    module Cardinality
      include Contradictions

      attr_reader :prop, :qualifier

      def validate!(schema)
        schema.object_property!(@prop)
        Filler.validate!(schema, @qualifier) if @qualifier
      end

      def type_dependencies = [@prop]

      def dependency_path
        Filler.restriction?(@qualifier) ? [@prop, *@qualifier.dependency_path] : [@prop]
      end

      def imposed_on(value, facts)
        Evidence.new(:nested_count, value, @prop, schema_key, facts)
      end

      def requirement(membership)
        proof_for(membership.subject, [membership])
      end

      # 正の下限は値の存在を保証する。上限だけでは保証しない。
      def requires_value? = respond_to?(:minimum) && minimum.positive?

      def refutation(ctx, id)
        denial = ctx.denial_evidence(id, self)
        return denial if denial

        reason = violation(ctx, id)
        Evidence.new(:impossible_count, id, @prop, schema_key, [reason]) if reason
      end

      def schema_key
        key = [kind, @prop, count]
        key << Filler.key(@qualifier) if @qualifier
        key.freeze
      end

      def to_turtle_expr
        predicate = @qualifier ? qualified_predicate : plain_predicate
        filler = @qualifier ? " ; owl:onClass #{Filler.turtle(@qualifier)}" : ""
        %Q([ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:#{predicate} "#{count}"^^xsd:nonNegativeInteger#{filler} ])
      end

      def matching_values(ctx, id)
        values = Array(ctx.property_value(id, @prop)).uniq
        return values unless @qualifier

        values.select { |v| ctx.records.key?(v) && Filler.matches?(ctx, v, @qualifier) }
      end

      def matching_evidence(ctx, id, value)
        edge = ctx.value_evidence(id, @prop, value)
        return edge unless @qualifier

        Evidence.new(:qualified_value, id, @prop, value, [edge, Filler.proof(ctx, value, @qualifier)])
      end

      private

      def initialize_scope(prop, **options)
        @prop = Onto.name!(prop)
        if options.key?(:is_a)
          target = options.fetch(:is_a)
          @qualifier = Filler.restriction?(target) ? target : Filler.normalize(target)
        end
        raise ArgumentError, "個数制約の型は is_a: で指定してください" unless (options.keys - [:is_a]).empty?
      end

      def qualifier_label = Filler.describe(Filler.key(@qualifier))

      def description
        return ":#{@prop}" unless @qualifier

        Filler.counted_values(":#{@prop}", Filler.key(@qualifier))
      end

      def unknown_types(ctx, id)
        return [] unless @qualifier

        Array(ctx.property_value(id, @prop)).uniq.filter_map do |value|
          known = ctx.registered_alias(value)
          next if known && (Filler.matches?(ctx, known, @qualifier) || Filler.exclusion(ctx, known, @qualifier))

          if Filler.restriction?(@qualifier)
            next ":#{value} は未登録です。" unless known

            next ":#{value} の判定: #{@qualifier.explain_failure(ctx, known).join}"
          end

          ":#{value} が #{qualifier_label} に属するかは未確定です。"
        end
      end

      def nested_lines(ctx, id, target, values = nil)
        return [] unless Filler.restriction?(@qualifier)

        values ||= Array(ctx.property_value(id, @prop)).uniq
        values.flat_map do |value|
          edge = %Q(  i_#{id} -->|":#{@prop}"| i_#{value}["#{value}"])
          next [edge] unless ctx.records.key?(value)

          [edge, *@qualifier.to_mermaid_lines(ctx, value, target)]
        end
      end

      def proof_for(id, premises)
        Evidence.cardinality(kind, id, @prop, count, @qualifier, premises)
      end
    end
  end
end
