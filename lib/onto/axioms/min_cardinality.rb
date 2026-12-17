# frozen_string_literal: true

module Onto
  module Axioms
    class MinCardinality
      attr_reader :prop, :minimum

      Witnesses = Data.define(:values, :conflict)
      private_constant :Witnesses

      def initialize(prop, minimum)
        @prop = Onto.name!(prop)
        unless minimum.is_a?(Integer) && minimum >= 0
          raise ArgumentError, "最小個数は 0 以上の整数で指定してください"
        end

        @minimum = minimum
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
      end

      def type_dependencies
        [@prop]
      end

      def schema_key
        [:min_cardinality, @prop, @minimum].freeze
      end

      def satisfied?(ctx, id)
        !witnesses(ctx, values(ctx, id)).nil? || !guaranteed_by(ctx, id).nil?
      end

      def evidence(ctx, id)
        candidates = values(ctx, id)
        proof = witnesses(ctx, candidates)
        unless proof
          return Evidence.new(:min_cardinality, id, @prop, @minimum, [ctx.evidence(id, guaranteed_by(ctx, id))])
        end

        premises = proof.values.map { |value| ctx.value_evidence(id, @prop, value) }
        if proof.conflict
          premises << proof.conflict
        else
          proof.values.combination(2) { |left, right| premises << ctx.difference_evidence(left, right) }
        end
        Evidence.new(:min_cardinality, id, @prop, @minimum, premises)
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        failure(ctx.records.fetch(id))
      end

      def contradictions(ctx, id)
        counterexamples(ctx.records.fetch(id))
      end

      def to_turtle_expr
        %Q([ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:minCardinality "#{@minimum}"^^xsd:nonNegativeInteger ])
      end

      def to_mermaid_lines(ctx, id, target)
        candidates = values(ctx, id)
        proof = witnesses(ctx, candidates)
        lines = candidates.map do |value|
          %Q(  i_#{id} -->|":#{@prop}"| i_#{value}["#{value}"])
        end
        if proof&.conflict
          lines << %Q(  i_#{id} -->|"#{proof.conflict.label}"| c_#{target})
        elsif proof
          proof.values.combination(2) do |left, right|
            lines << %Q(  i_#{left} ---|"別個体"| i_#{right})
          end
        elsif (source = guaranteed_by(ctx, id, target))
          lines << %Q(  i_#{id} -->|":#{@prop} が #{@minimum} 個以上"| c_#{source}["#{source}"])
        else
          failure(ctx.records.fetch(id)).each do |message|
            lines << %Q(  i_#{id} -.->|"#{message}"| c_#{target})
          end
        end
        lines
      end

      private

      def guaranteed_by(ctx, id, except = nil)
        ctx.requirement_source(id, except: except) do |rule|
          case rule
          when MinCardinality then rule.prop == @prop && rule.minimum >= @minimum
          when SomeValuesFrom then rule.prop == @prop && @minimum == 1
          end
        end
      end

      def values(ctx, id)
        Array(ctx.property_value(id, @prop)).uniq
      end

      def failure(record)
        reasons = counterexamples(record)
        return reasons unless reasons.empty?

        [":#{@prop} に互いに異なる #{@minimum} 個の値があることは未確定です。"]
      end

      # 閉鎖で定まる上限は明示した ID の数。推論された別名では増えない。
      def counterexamples(record)
        return [] unless record.closed?(@prop)

        count = Array(record.props[@prop]).uniq.size
        return [] if count >= @minimum

        ["反例: 閉鎖された :#{@prop} は最大 #{count} 個で、必要な #{@minimum} 個に届きません。"]
      end

      # 候補は選んだ値のすべてと相異性が確認できる値に絞る。
      def witnesses(ctx, values)
        if @minimum == 2
          values.combination(2) do |left, right|
            return Witnesses.new([left, right], nil) if ctx.different?(left, right)
          end
          # 特定の二者を区別できなくても全員が同一ではあり得ない場合がある。
          conflict = ctx.coincidence_conflict(values) if values.size > 2
          return conflict && Witnesses.new(values, conflict)
        end

        pending = [[[], values]]
        until pending.empty?
          chosen, candidates = pending.pop
          needed = @minimum - chosen.size
          return Witnesses.new(chosen, nil) if needed.zero?
          next if candidates.size < needed

          first, *rest = candidates
          return Witnesses.new(chosen + [first], nil) if needed == 1

          pending << [chosen, rest] if rest.size >= needed
          compatible = rest.select { |value| ctx.different?(first, value) }
          pending << [chosen + [first], compatible] if compatible.size >= needed - 1
        end
        nil
      end
    end
  end
end
