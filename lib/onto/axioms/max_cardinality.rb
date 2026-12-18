# frozen_string_literal: true

module Onto
  module Axioms
    class MaxCardinality
      include Cardinality
      attr_reader :maximum

      def initialize(prop, maximum, **options)
        initialize_scope(prop, **options)
        unless maximum.is_a?(Integer) && maximum >= 0
          raise ArgumentError, "最大個数は 0 以上の整数で指定してください"
        end

        @maximum = maximum
        @overflow = MinCardinality.new(@prop, maximum + 1, **options)
        @full = MinCardinality.new(@prop, maximum, **options)
        freeze
      end

      def satisfied?(ctx, id)
        !limit(ctx, id).nil?
      end

      def evidence(ctx, id)
        proof_for(id, [limit(ctx, id)])
      end

      # 参照自体の否定と、参照先の型の否定で同じ証拠を使う。
      def saturation(ctx, id, value, known = matching_values(ctx, id))
        return if known.size < @maximum

        differences = {}
        known.each do |other|
          proof = ctx.difference_evidence(value, other)
          differences[other] = proof if proof
        end
        return if differences.size < @maximum

        selected = differences.keys
        full = @full.witness_evidence(ctx, id, selected) { |ids| selected = ids }
        [full, *differences.values_at(*selected)] if full
      end

      def each_consequence(ctx, id, membership)
        return unless @qualifier

        known = matching_values(ctx, id)
        return if known.size < @maximum

        if @maximum > 1 && known.size > @maximum
          each_alias_consequence(ctx, id, membership, known) { |proof| yield proof }
        end

        (Array(ctx.property_value(id, @prop)) - known).uniq.each do |value|
          next unless ctx.records.key?(value)
          next if Filler.exclusion(ctx, value, @qualifier)

          full = saturation(ctx, id, value, known)
          next unless full

          reasons = [proof_for(id, [membership]), ctx.value_evidence(id, @prop, value), *full]
          # 和集合の外ならすべての枝の外、補集合の外なら元の型に属する。
          if Filler.restriction?(@qualifier)
            rule = DeniedRestriction.new(@qualifier)
            yield rule.imposed_on(value, reasons), rule
          elsif @qualifier.is_a?(UnionOf) && @qualifier.names.all?(Symbol)
            @qualifier.names.each do |name|
              yield Evidence.new(:limit_exclusion, value, :not_a, name, reasons) unless ctx.disjoint_from?(value, name)
            end
          elsif @qualifier.is_a?(ComplementOf) && @qualifier.name.is_a?(Symbol)
            yield Evidence.new(:limit_member, value, :type, @qualifier.name, reasons)
          elsif @qualifier.is_a?(ClassExpression)
            rule = ComplementOf.new(@qualifier)
            yield Evidence.new(:limit_expression, value, :satisfies, rule.schema_key, reasons), rule
          else
            yield Evidence.new(:limit_exclusion, value, :not_a, @qualifier, reasons)
          end
        end
      end

      def each_violation(ctx, id)
        overflow = violation(ctx, id)
        return unless overflow

        yield "反例: #{description}の個数は少なくとも #{@maximum + 1} 個で、上限 #{@maximum} 個を超えます。", overflow
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        if @qualifier
          reason = ctx.closure_owner(id, @prop) ? "閉鎖した候補を絞り込めません。" : "閉鎖または上限の根拠が必要です。"
          return ["#{description}が #{@maximum} 個以下かは未確定です。#{reason}", *unknown_types(ctx, id)]
        end

        [":#{@prop} が #{@maximum} 個以下であることは未確定です。閉鎖または上限の根拠が必要です。"]
      end

      def to_mermaid_lines(ctx, id, target)
        lines = nested_lines(ctx, id, target)
        if (bound = limit(ctx, id, except: target))
          label = @qualifier ? "#{description}は #{@maximum} 個以下。#{bound.label}" : bound.label
          node = ["bound", id, @prop, @maximum, @qualifier && Filler.key(@qualifier)].compact.join("_")
          lines << %Q(  i_#{id} --> #{node}["#{label}"])
        else
          explain_failure(ctx, id).each { |msg| lines << %Q(  i_#{id} -.->|"#{msg}"| c_#{target}) }
        end
        lines
      end

      private

      def violation(ctx, id)
        @overflow.evidence(ctx, id) if @overflow.satisfied?(ctx, id)
      end

      def kind = :max_cardinality
      def count = @maximum
      def plain_predicate = "maxCardinality"
      def qualified_predicate = "maxQualifiedCardinality"

      def limit(ctx, id, except: nil)
        ctx.upper_bound(id, @prop, @maximum, qualifier: @qualifier, except: except)
      end

      # 上限と同じ数の別個体が確定したら、他の対象もそのいずれかと同一。
      # 候補が複数なら、全候補に共通する型だけを導く。
      def each_alias_consequence(ctx, id, membership, known)
        anchors = nil
        full = @full.witness_evidence(ctx, id, known.sort) { |ids| anchors = ids }
        return unless anchors

        (known - anchors).each do |value|
          next if anchors.any? { |other| ctx.same_as?(value, other) }

          reasons = [proof_for(id, [membership]), full, matching_evidence(ctx, id, value)]
          candidates = anchors.reject do |other|
            difference = ctx.difference_evidence(value, other)
            reasons << difference if difference
            difference
          end
          next if candidates.empty? # 不動点の上限検査で反例となる。

          if candidates.one?
            yield Evidence.new(:same_as, value, :same_as, candidates.first, reasons)
          else
            common = candidates.map { |other| ctx.types_map.fetch(other) }.reduce(:&)
            (common - ctx.types_map.fetch(value)).each do |type|
              facts = candidates.map { |other| ctx.evidence(other, type) }
              yield Evidence.new(:common_type, value, :type, type, reasons + facts)
            end
          end
        end
      end
    end
  end
end
