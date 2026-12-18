# frozen_string_literal: true

module Onto
  module Axioms
    # 値空間で異なるリテラルを数える。既知の値の個数は下限にしかならない。
    class DataCardinality
      include Contradictions

      PREDICATES = { min: "minCardinality", max: "maxCardinality", exact: "cardinality" }.freeze
      attr_reader :prop, :minimum, :maximum, :schema_key

      def initialize(kind, prop, count)
        raise ArgumentError, "個数は 0 以上の整数で指定してください" unless count.is_a?(Integer) && count >= 0

        @prop = Onto.name!(prop)
        @predicate = PREDICATES.fetch(kind)
        @minimum = kind == :max ? 0 : count
        @maximum = count unless kind == :min
        @schema_key = [:"data_#{kind}_cardinality", prop, count].freeze
        freeze
      end

      def validate!(schema)
        return if schema.property!(prop).literal?

        raise ArgumentError, ":#{prop} にはリテラルのプロパティが必要です"
      end

      def type_dependencies = []
      def requires_value? = minimum.positive?
      def satisfied?(ctx, id) = !evidence(ctx, id).nil?
      def requirement(membership) = Evidence.new(:data_count, membership.subject, prop, schema_key, [membership])

      def each_required_value(ctx, id, membership)
        return unless requires_value?

        bounds = ctx.data_bounds(id, prop)
        return unless bounds.candidates.capacity == minimum

        known = Array(ctx.property_value(id, prop)).to_set
        return if known.size >= minimum

        facts = [requirement(membership), *bounds.range_proofs]
        bounds.candidates.each do |value|
          yield Evidence.new(:range_value, id, prop, value, facts) unless known.include?(value)
        end
      end

      def covered_by?(bounds)
        bounds.lower >= minimum && (!maximum || (bounds.upper && bounds.upper <= maximum))
      end

      def evidence(ctx, id, except: nil)
        bounds = ctx.data_bounds(id, prop, except: except)
        return unless covered_by?(bounds)

        facts = []
        facts.concat(bounds.lower_proofs) if minimum.positive?
        facts.concat(bounds.upper_proofs) if maximum
        Evidence.new(:data_count, id, prop, schema_key, facts.uniq)
      end

      def refutation(ctx, id)
        denial = ctx.denial_evidence(id, self)
        return denial if denial

        bounds = ctx.data_bounds(id, prop)
        if maximum && bounds.lower > maximum
          Evidence.new(:data_excess, id, prop, maximum, bounds.lower_proofs)
        elsif bounds.upper && bounds.upper < minimum
          Evidence.new(:data_shortage, id, prop, minimum, bounds.upper_proofs)
        end
      end

      def each_violation(ctx, id)
        proof = refutation(ctx, id)
        yield proof.label, proof if proof
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        failure = refutation(ctx, id)
        return [failure.label] if failure

        bounds = ctx.data_bounds(id, prop)
        ["#{Filler.describe(schema_key)}は未確定です。下限は #{bounds.lower}、上限は #{bounds.upper || '不明'} です。"]
      end

      def to_turtle_expr
        %Q([ a owl:Restriction ; owl:onProperty :#{prop} ; owl:#{@predicate} "#{schema_key.last}"^^xsd:nonNegativeInteger ])
      end

      def to_mermaid_lines(ctx, id, target)
        proof = evidence(ctx, id, except: target)
        lines = proof ? [proof.label, *proof.premises.map(&:label)] : explain_failure(ctx, id)
        lines.map { |s| %Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(s)}"| c_#{target}) }
      end
    end
  end
end
