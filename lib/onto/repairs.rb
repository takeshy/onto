# frozen_string_literal: true

module Onto
  # 撤回だけを探索し、実際に再推論できた候補を返す。元の World は変更しない。
  class Repairs
    Edit = Data.define(:kind, :id, :field, :value) do
      def self.explicit(records, differences, identities)
        edits = []
        identities.each { |a, b| edits << Edit.new(:same, a, b, nil) }
        differences.each { |a, b| edits << Edit.new(:different, a, b, nil) }
        records.each do |id, record|
          record.asserted_types.each { |type| edits << Edit.new(:type, id, type, nil) }
          record.negative_types.each { |type| edits << Edit.new(:not_a, id, type, nil) }
          record.negative_assertions.each { |p, v| edits << Edit.new(:negative, id, p, v) }
          record.closed_properties.each { |p| edits << Edit.new(:closed, id, p, nil) }
          record.props.each do |p, raw|
            Array(raw).uniq.each { |v| edits << Edit.new(:value, id, p, v) }
          end
        end
        edits
      end

      def self.supports(roots)
        pending = roots.dup
        seen = {}.compare_by_identity
        edits = Set.new
        pending.each do |proof|
          next if seen[proof]

          seen[proof] = true
          pending.concat(proof.premises)
          id, prop, value = proof.subject, proof.predicate, proof.object
          case proof.kind
          when :asserted then edits << Edit.new(:type, id, value, nil)
          when :negative_type then edits << Edit.new(:not_a, id, value, nil)
          when :negative_assertion then edits << Edit.new(:negative, id, prop, value)
          when :closed then edits << Edit.new(:closed, id, prop, nil)
          when :value then edits << Edit.new(:value, id, prop, value)
          when :asserted_identity, :different
            left, right = [id, value].sort
            edits << Edit.new(proof.kind == :different ? :different : :same, left, right, nil)
          end
        end
        edits
      end

      # 閉じた列挙の縮小は別の強い公理になるため、証明の探索では閉鎖も外す。
      def withdraw(world)
        world[id].open_property!(field) if kind == :value && world[id].closed?(field)
        apply(world)
      end

      def apply(world)
        case kind
        when :same then world.retract_same!(id, field)
        when :different then world.retract_different!(id, field)
        else apply_record(world[id])
        end
      end

      def apply_record(record)
        case kind
        when :type then record.retract_type!(field)
        when :not_a then record.retract_not_type!(field)
        when :negative then record.retract_not!(field, value)
        when :closed then record.open_property!(field)
        when :value
          raw = record.props.fetch(field)
          citations = record.fact_sources
          record.set!(field, raw.is_a?(Array) ? raw.reject { |v| v == value } : nil)
          citations.each do |(kind, prop, item), ids|
            record.cite!(kind, prop, item, ids) if kind == :value && prop == field && item != value
          end
        end
      end

      def explain
        case kind
        when :type then ":#{id} の :#{field} への所属を撤回"
        when :not_a then ":#{id} の :#{field} への非所属を撤回"
        when :value then ":#{id} の :#{field} から #{value.inspect} を除去"
        when :negative then ":#{id} の :#{field} の #{value.inspect} の否定を撤回"
        when :closed then ":#{id} の :#{field} の閉鎖を解除"
        when :same then ":#{id} と :#{field} の同一性を撤回"
        when :different then ":#{id} と :#{field} の相異性を撤回"
        end
      end
    end

    Candidate = Data.define(:edits, :snapshot, :sources, :violations, :affected_ids, :lost_types, :lost_methods, :rank) do
      def explain = edits.map(&:explain).join("\n")
      def to_world = snapshot.to_world
    end

    attr_reader :conflicts, :candidates, :trials

    def initialize(world, records, differences, max_changes: 1, limit: 10, max_trials: 100, **options)
      unless [max_changes, limit, max_trials].all? { |n| n.is_a?(Integer) && n.positive? }
        raise ArgumentError, "max_changes、limit、max_trials は正の整数で指定してください"
      end

      policy = Policy.new(world, records, **options)
      @profiles = policy.profiles
      @source_ids = policy.source_ids
      @options = policy.options.merge(max_changes: max_changes, limit: limit, max_trials: max_trials).freeze
      @trials = 0
      @truncated = false
      @candidates = []
      @conflicts = conflicts_in(world)
      unless @conflicts.empty?
        @input = world.dup
        edits = withdrawals(records, differences, world.asserted_identity_pairs)
        search(@input, policy.eligible(edits), max_changes, limit, max_trials, policy)
        if policy.ranked?
          ordered = @candidates.each_with_index.sort_by { |candidate, i| [candidate.rank, i] }
          @truncated = true if ordered.size > limit
          @candidates = ordered.first(limit).map(&:first)
        end
      end
      @candidates.freeze
      freeze
    end

    def truncated? = @truncated

    def recheck(world, candidate)
      check_selection!(world, candidate)
      input_diff = @input.fact_diff(world)
      missing = @source_ids - world.sources.keys
      current = world.repairs(**@options) if missing.empty?
      Recheck.new(candidate, current, missing, input_diff)
    end

    def apply_to(world, candidate, validate: nil, strict_methods: false)
      check_selection!(world, candidate)
      profiles = @profiles | Validation.profiles(world.schema, validate)
      world.transaction(validate: profiles, strict_methods: strict_methods) do |draft|
        unless draft.same_facts?(@input)
          error = StaleWorldError.new("修正候補の探索後に World が変更されました。候補を再確認してください",
                                      input_diff: @input.fact_diff(draft))
          return TransactionResult.new(nil, [].freeze, error)
        end
        candidate.edits.each { |edit| edit.apply(draft) }
      end
    end

    private

    def check_selection!(world, candidate)
      unless candidates.any? { |item| item.equal?(candidate) }
        raise ArgumentError, "この探索結果から修正候補を選んでください"
      end
      unless world.is_a?(World) && world.schema.equal?(@input.schema)
        raise ArgumentError, "同じスキーマの World が必要です"
      end
    end

    def conflicts_in(world)
      world.reason
      [].freeze
    rescue InconsistencyError => e
      e.conflicts
    end

    def withdrawals(records, differences, identities)
      edits = Edit.explicit(records, differences, identities)
      # 一つの証明には出ない事実もあるため、優先順位だけを変える。
      likely = Edit.supports(@conflicts.map(&:evidence))
      edits.partition { |edit| likely.include?(edit) }.flatten(1)
    end

    def search(world, edits, depth, limit, max_trials, policy)
      1.upto([depth, edits.size].min) do |size|
        edits.combination(size) do |changes|
          if @trials >= max_trials || (!policy.ranked? && @candidates.size >= limit)
            @truncated = true
            return
          end
          @trials += 1
          next if @candidates.any? { |candidate| (candidate.edits - changes).empty? }

          copy = world.dup
          changes.each { |edit| edit.apply(copy) }
          begin
            snapshot = copy.reason
          rescue InconsistencyError, ProjectionError
            next
          end
          @candidates << policy.candidate(changes, snapshot)
        end
      end
    end
  end
end
