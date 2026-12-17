# frozen_string_literal: true

module Onto
  module Axioms
    # 個数制約の対象はプロパティの全値、または指定した概念に属する値。
    module Cardinality
      attr_reader :prop, :qualifier

      def validate!(schema)
        schema.object_property!(@prop)
        schema.ancestors_of(@qualifier) if @qualifier
      end

      def type_dependencies = [@prop]

      def schema_key
        key = [kind, @prop, count]
        key << @qualifier if @qualifier
        key.freeze
      end

      def to_turtle_expr
        predicate = @qualifier ? qualified_predicate : plain_predicate
        filler = @qualifier ? " ; owl:onClass :#{@qualifier}" : ""
        %Q([ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:#{predicate} "#{count}"^^xsd:nonNegativeInteger#{filler} ])
      end

      def matching_values(ctx, id)
        values = Array(ctx.property_value(id, @prop)).uniq
        return values unless @qualifier

        values.select { |v| ctx.records.key?(v) && ctx.instance_of?(v, @qualifier) }
      end

      def matching_evidence(ctx, id, value)
        edge = ctx.value_evidence(id, @prop, value)
        return edge unless @qualifier

        Evidence.new(:qualified_value, id, @prop, value, [edge, ctx.evidence(value, @qualifier)])
      end

      private

      def initialize_scope(prop, **options)
        @prop = Onto.name!(prop)
        @qualifier = Onto.name!(options[:is_a]) if options.key?(:is_a)
        raise ArgumentError, "個数制約の型は is_a: で指定してください" unless (options.keys - [:is_a]).empty?
      end

      def description
        @qualifier ? ":#{@prop} のうち :#{@qualifier} に属する値" : ":#{@prop}"
      end

      def unknown_types(ctx, id)
        return [] unless @qualifier

        Array(ctx.property_value(id, @prop)).uniq.filter_map do |value|
          known = ctx.registered_alias(value)
          next if known && (ctx.instance_of?(known, @qualifier) || ctx.disjoint_from?(known, @qualifier))

          ":#{value} が :#{@qualifier} に属するかは未確定です。"
        end
      end

      def proof_for(id, premises)
        Evidence.cardinality(kind, id, @prop, count, @qualifier, premises)
      end
    end
  end
end
