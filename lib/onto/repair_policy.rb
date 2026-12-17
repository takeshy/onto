# frozen_string_literal: true

module Onto
  class Repairs
    # 信頼度と業務上の損失は候補の優先順位にだけ使い、推論の前提にはしない。
    class Policy
      attr_reader :profiles, :source_ids, :options, :contracts

      def initialize(world, records, protect_sources: [], prefer_retracting: [], source_weights: {},
                     baseline: nil, validate: nil, ensure_contract: nil, **protection)
        @protection = Protection.new(world.schema, **protection)
        requested = Validation.contracts(world.schema, ensure_contract)
        @contracts = (requested + [@protection.contract].compact).freeze
        unless baseline.nil? || (baseline.is_a?(Snapshot) && baseline.schema.equal?(world.schema))
          raise ArgumentError, "baseline には同じスキーマの Snapshot が必要です"
        end
        unless protect_sources.is_a?(Array) && prefer_retracting.is_a?(Array) &&
               source_weights.is_a?(Hash) && source_weights.values.all? { |w| w.is_a?(Integer) && w >= 0 }
          raise ArgumentError, "出典は配列、重みは非負の整数を値に持つ Hash で指定してください"
        end
        sources = world.sources
        @source_ids = (protect_sources | prefer_retracting | source_weights.keys).freeze
        @source_ids.each do |source|
          raise ArgumentError, "未登録の出典 #{source.inspect}" unless sources.key?(source)
        end

        @protected = protect_sources.dup.freeze
        @preferred = prefer_retracting.dup.freeze
        @weights = source_weights.dup.freeze
        @records, @baseline = records, baseline
        @profiles = Validation.profiles(world.schema, validate)
        @options = { protect_sources: @protected, prefer_retracting: @preferred, source_weights: @weights,
                     baseline: @baseline, validate: @profiles, ensure_contract: requested }.merge(@protection.options).freeze
      end

      def ranked?
        @baseline || !@profiles.empty? || !@preferred.empty? || !@weights.empty?
      end

      def eligible(edits)
        @protection.eligible(edits).reject { |edit| sources_for(edit).intersect?(@protected) }
      end

      def satisfied?(snapshot) = @contracts.all? { |contract| contract.validate(snapshot).valid? }

      def candidate(edits, snapshot)
        sources = edits.flat_map { |edit| sources_for(edit) }.uniq.sort.freeze
        violations = Validation.violations(@profiles, snapshot)
        diff = @baseline&.diff(snapshot)
        ids = diff ? diff.changed_ids : edited_ids(edits)
        types = changes(diff, :removed_types)
        methods = changes(diff, :removed_methods)
        opened = edits.filter_map do |edit|
          next unless %i[closed value].include?(edit.kind) && @records.fetch(edit.id).closed?(edit.field)

          [edit.id, edit.field].freeze
        end.uniq.freeze
        weight = sources.sum { |id| @weights.fetch(id, 0) }
        rank = [violations.size, edits.size, weight, -(sources & @preferred).size,
                count(methods), count(types), ids.size].freeze
        Candidate.new(edits.freeze, snapshot, sources, violations, ids, types, methods, rank,
                      changes(diff, :added_types), changes(diff, :added_methods), opened)
      end

      private

      def sources_for(edit)
        facts = @records[edit.id]&.fact_sources
        return [] unless facts

        ids = facts.fetch([edit.kind, edit.field, edit.value], [])
        # 値の編集は列挙の完全性に付いた出典も外す。
        edit.kind == :value ? ids | facts.fetch([:closed, edit.field, nil], []) : ids
      end

      def edited_ids(edits)
        edits.flat_map { |e| %i[same different].include?(e.kind) ? [e.id, e.field] : [e.id] }.uniq.freeze
      end

      def changes(diff, field)
        return unless diff

        diff.changed_ids.each_with_object({}) do |id, lost|
          values = diff[id].public_send(field)
          lost[id] = values unless values.empty?
        end.freeze
      end

      def count(losses)
        losses ? losses.values.sum(&:size) : 0
      end
    end
    private_constant :Policy
  end
end
