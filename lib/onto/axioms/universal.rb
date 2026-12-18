# frozen_string_literal: true

module Onto
  module Axioms
    class Universal
      include Contradictions

      attr_reader :prop, :target, :scope

      def initialize(prop, target)
        @prop = Onto.name!(prop)
        @target = if is_a?(AllValuesFrom) && (target.is_a?(ClassExpression) || Filler.restriction?(target))
                    target
                  else
                    Onto.name!(target)
                  end
        @scope = is_a?(AllValuesFromNot) ? ComplementOf.new(@target) : @target
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
        Filler.validate!(schema, @target)
      end

      def type_dependencies
        [@prop]
      end

      def dependency_path
        Filler.restriction?(@target) ? [@prop, *@target.dependency_path] : [@prop]
      end

      def excludes?(schema, concept)
        taxonomy = schema.is_a?(Taxonomy) ? schema : schema.taxonomy
        return true if taxonomy&.empty_scope_proof(@scope)
        return false unless concept

        if is_a?(AllValuesFromNot)
          Filler.covers?(schema, @target, concept)
        else
          Filler.disjoint?(schema, concept, @target)
        end
      end

      def implies?(schema, concept)
        Filler.covers?(schema, concept, @scope)
      end

      def implied_by_zero?(taxonomy, rule)
        return false unless Filler.counted?(rule) && Filler.maximum(rule) == 0
        return false unless taxonomy.super_properties_of(@prop).include?(rule.prop)

        !rule.qualifier || (@scope.is_a?(ComplementOf) && Filler.covers?(taxonomy, rule.qualifier, @scope.name))
      end

      # 値域は未列挙の値にも適用される。下位の値域は上位に広げない。
      def schema_evidence(taxonomy)
        schema = taxonomy.schema
        empty = schema.empty_property_proof(@prop)
        return empty if empty

        schema.super_properties_of(@prop).each do |name|
          range = schema.property!(name).range
          next unless range && Filler.covers?(taxonomy, @scope, range)

          return Evidence.new(:property_range, name, :range, range)
        end
        nil
      end

      # 所属済みの個体には全称制約が必要条件として働く。既知の値への適用には閉鎖不要。
      def each_consequence(ctx, id, membership)
        Array(ctx.property_value(id, @prop)).uniq.each do |value|
          next unless ctx.records.key?(value)

          edge = ctx.value_evidence(id, @prop, value)
          yield consequence(value, [membership, edge])
        end
      end

      def schema_key
        [kind, @prop, Filler.key(@target)].freeze
      end

      # どの候補が全称条件を満たしても、全候補の共通の参照先には同じ条件がかかる。
      def each_common_consequence(ctx, candidates, facts)
        return unless candidates.all? { |id| ctx.records.key?(id) }

        common = candidates.map { |id| Array(ctx.property_value(id, @prop)) }.reduce(:&)
        common.each do |value|
          next unless ctx.records.key?(value)

          edges = candidates.map { |id| ctx.value_evidence(id, @prop, value) }
          proof = Evidence.new(:common_value, value, @prop, schema_key, [*facts, *edges])
          yield consequence(value, [proof])
        end
      end

      def imposed_on(value, facts)
        Evidence.new(:nested_all, value, @prop, schema_key, facts)
      end

      # 反例が一つあれば、一覧が未閉鎖でも全称条件を否定できる。
      def refutation(ctx, id)
        denial = ctx.denial_evidence(id, self)
        return denial if denial

        each_counterexample(ctx, id) { |_, proof| return proof }
        source = ctx.incompatible_minimum(id, self)
        Evidence.new(:impossible_all, id, @prop, schema_key, [source]) if source
      end

      def satisfied?(ctx, id)
        each_failure(ctx, id, diagnose: false) { return false }
        true
      end

      def explain_failure(ctx, id)
        each_failure(ctx, id).map { |_, message| message }
      end

      def evidence(ctx, id)
        if (source = ctx.universal_evidence(id, self))
          return Evidence.new(kind, id, @prop, Filler.key(@target), [source])
        end

        owner = ctx.closure_owner(id, @prop)
        premises = [ctx.closure_evidence(owner, @prop)]
        premises << ctx.identity_evidence(id, owner) if owner != id
        Array(ctx.property_value(id, @prop)).uniq.each do |value|
          # 別名の型がこの全称条件から初めて分かる場合は、証明に自分自身を含めない。
          next unless ctx.records.key?(value) && matches?(ctx, value)

          premises << ctx.value_evidence(id, @prop, value, [value_proof(ctx, value)])
        end
        Evidence.new(kind, id, @prop, Filler.key(@target), premises)
      end

      def to_turtle_expr
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:allValuesFrom #{filler} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        lines = Array(ctx.property_value(id, @prop)).map do |v|
          label = ":#{@prop}"
          label += " (#{Filler.describe(@target.schema_key)})" if @target.is_a?(ClassExpression)
          %Q(  i_#{id} -->|"#{label}"| i_#{v}["#{v}"])
        end
        if (proof = ctx.universal_evidence(id, self, except: target))
          lines << %Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(proof.label)}"| c_#{target})
        else
          each_failure(ctx, id, except: target) do |source, message|
            lines << %Q(  i_#{source} -.->|"#{message}"| c_#{target})
          end
        end
        if Filler.restriction?(@target)
          Array(ctx.property_value(id, @prop)).uniq.each do |value|
            lines.concat(@target.to_mermaid_lines(ctx, value, target)) if ctx.records.key?(value)
          end
        end
        lines
      end

      def conflict_with(ctx, owner, proof, other)
        conflict = refutation(ctx, other)
        return unless conflict

        Evidence.new(conflict_kind, owner, @prop, Filler.key(@target), [proof, *conflict.premises])
      end

      private

      def each_counterexample(ctx, id)
        Array(ctx.property_value(id, @prop)).each do |value|
          next unless ctx.records.key?(value)

          proof = counterexample_proof(ctx, value)
          next unless proof

          facts = [ctx.relation_evidence(id, @prop, value), proof]
          yield value, Evidence.new(:impossible_all, id, @prop, schema_key, facts)
        end
      end

      # 推論中は肯定的な証拠だけで成立を判定する。矛盾は不動点で別途調べる。
      def each_failure(ctx, id, except: nil, diagnose: true)
        return enum_for(__method__, ctx, id, except: except) unless block_given?
        return if ctx.universal_evidence(id, self, except: except)
        if diagnose && (source = ctx.incompatible_minimum(id, self))
          yield id, "反例: :#{@prop} に条件を満たせない値が必要です。#{source.label}"
        end

        owner = ctx.closure_owner(id, @prop)
        yield id, ":#{@prop} が未閉鎖です。" unless owner
        # 閉鎖の上限は明示リスト。後から推論した辺は同じ候補への別名であり得る。
        # 全候補と別個体だと確定した場合は不動点で閉鎖違反を検出する。
        inferred = ctx.inferred_properties(owner)[@prop] if owner
        Array(ctx.property_value(owner || id, @prop)).each do |v|
          registered = ctx.registered_alias(v)
          unless registered
            next if inferred&.include?(v)

            yield v, ":#{@prop} の値 :#{v} は未登録です。"
            next
          end
          next if matches?(ctx, registered)
          derived = inferred&.include?(v)
          refuted = counterexample?(ctx, registered) if diagnose || derived
          next if derived && !refuted

          if !diagnose
            yield v, nil
          elsif @target.is_a?(Universal) || @target.is_a?(Cardinality)
            details = @target.explain_failure(ctx, registered)
            yield v, ":#{v} の判定: #{details.join}"
          else
            yield v, failure(v, refuted)
          end
        end
      end
    end
  end
end
