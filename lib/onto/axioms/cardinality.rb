# frozen_string_literal: true

module Onto
  module Axioms
    # 個数制約の対象はプロパティの全値、または指定した概念に属する値。
    module Cardinality
      include Contradictions

      attr_reader :prop, :qualifier

      def validate!(schema)
        schema.object_property!(@prop)
        Filler.validate!(schema, @qualifier) if @qualifier
      end

      def type_dependencies = [@prop]
      def dependency_path = [@prop]

      def imposed_on(value, facts)
        Evidence.new(:nested_count, value, @prop, schema_key, facts)
      end

      def requirement(membership)
        proof_for(membership.subject, [membership])
      end

      # 正の下限は値の存在を保証する。上限だけでは保証しない。
      def requires_value? = respond_to?(:minimum) && minimum.positive?

      def refutation(ctx, id)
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
        @qualifier = Filler.normalize(options[:is_a]) if options.key?(:is_a)
        raise ArgumentError, "個数制約の型は is_a: で指定してください" unless (options.keys - [:is_a]).empty?
      end

      def qualifier_label = Filler.describe(Filler.key(@qualifier))

      def description
        @qualifier ? ":#{@prop} のうち #{qualifier_label} に属する値" : ":#{@prop}"
      end

      def unknown_types(ctx, id)
        return [] unless @qualifier

        Array(ctx.property_value(id, @prop)).uniq.filter_map do |value|
          known = ctx.registered_alias(value)
          next if known && (Filler.matches?(ctx, known, @qualifier) || Filler.exclusion(ctx, known, @qualifier))

          ":#{value} が #{qualifier_label} に属するかは未確定です。"
        end
      end

      def proof_for(id, premises)
        Evidence.cardinality(kind, id, @prop, count, @qualifier, premises)
      end
    end
  end
end
