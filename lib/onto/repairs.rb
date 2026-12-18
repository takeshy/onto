# frozen_string_literal: true

module Onto
  # 明示事実の撤回と、契約のために許可された追加をコピー上で検査する。
  class Repairs
    Edit = Data.define(:kind, :id, :field, :value) do
      def self.parse(schema, item)
        parts = item.is_a?(Edit) ? item.deconstruct : item
        unless parts.is_a?(Array) && (3..4).cover?(parts.length)
          raise ArgumentError, "事実には種別、個体 ID、項目、必要に応じて値を指定してください"
        end
        kind, id, field, value = parts
        Onto.name!(id)
        Onto.name!(field)
        if %i[value negative].include?(kind)
          value = ValueMatch.new(schema, field, value).expected
        else
          raise ArgumentError, "この事実に値は指定できません" unless value.nil?
          case kind
          when :type, :not_a then schema.ancestors_of(field)
          when :closed then schema.object_property!(field)
          when :same, :different then id, field = [id, field].sort
          else raise ArgumentError, "未対応の事実 #{kind.inspect}"
          end
        end
        new(kind, id, field, value)
      end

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

      def apply(world)
        case kind
        when :same then world.retract_same!(id, field)
        when :different then world.retract_different!(id, field)
        else apply_record(world[id])
        end
      end

      alias withdraw apply

      def apply_record(record)
        case kind
        when :type then record.retract_type!(field)
        when :not_a then record.retract_not_type!(field)
        when :negative then record.retract_not!(field, value)
        when :closed then record.open_property!(field)
        when :value then record.retract_value!(field, value)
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

    Candidate = Data.define(:edits, :snapshot, :sources, :violations, :affected_ids, :lost_types, :lost_methods,
                            :rank, :added_types, :added_methods, :opened_properties) do
      def explain
        lines = edits.map(&:explain)
        opened_properties.each { |id, prop| lines << ":#{id} の :#{prop} の閉鎖を解除" }
        lines.uniq.join("\n")
      end

      def to_world = snapshot.to_world
    end

    attr_reader :conflicts, :candidates, :trials, :violations, :diagnostics

    def initialize(world, records, differences, goal = nil, max_changes: 1, limit: 10, max_trials: 100,
                   require_valid: false, **options)
      unless [max_changes, limit, max_trials].all? { |n| n.is_a?(Integer) && n.positive? }
        raise ArgumentError, "max_changes、limit、max_trials は正の整数で指定してください"
      end

      raise ArgumentError, "require_valid は真偽値で指定してください" unless [true, false].include?(require_valid)

      @require_valid = require_valid
      @goal = goal
      if goal
        options[:ensure_contract] = goal.contracts | Validation.contracts(world.schema, options[:ensure_contract])
      end
      policy = Policy.new(world, records, **options)
      @profiles = policy.profiles
      @contracts = policy.contracts
      @source_ids = policy.source_ids
      @options = policy.options.merge(max_changes: max_changes, limit: limit, max_trials: max_trials,
                                      require_valid: require_valid).freeze
      @trials = 0
      @diagnostics = Diagnostics.new
      @candidates = []
      @violations = [].freeze
      @conflicts = conflicts_in(world)
      unless resolved?
        @input = world.dup
        edits = withdrawals(records, differences, world.asserted_identity_pairs)
        additions = goal ? goal.additions(records, edits, diagnostics) : []
        eligible = policy.eligible(additions + edits, diagnostics)
        eligible.reject! { |edit| diagnostics.exclude(:not_permitted, edit) unless goal.permits?(edit) } if goal
        @stop = eligible.empty? ? :no_edits : :exhausted
        search(@input, eligible, max_changes, limit, max_trials, policy)
        if policy.ranked?
          ordered = @candidates.each_with_index.sort_by { |candidate, i| [candidate.rank, i] }
          @stop = :limit if ordered.size > limit && @stop != :max_trials
          @candidates = ordered.first(limit).map(&:first)
        end
      end
      @method_hints = (candidates.empty? ? method_hints(@original) : []).freeze
      @original = nil
      diagnostics.finish(eligible&.size || 0, @stop || :resolved)
      @candidates.freeze
      freeze
    end

    def truncated? = %i[max_trials limit].include?(diagnostics.stop_reason)
    def resolved? = conflicts.empty? && violations.empty?
    def contract_goal? = !@goal.nil?

    def recheck(world, candidate)
      check_selection!(world, candidate)
      input_diff = @input.fact_diff(world)
      missing = @source_ids - world.sources.keys
      if missing.empty?
        current = @goal ? @goal.recheck(world, @options) : world.repairs(**@options)
      end
      Recheck.new(candidate, current, missing, input_diff)
    end

    def apply_to(world, candidate, validate: nil, strict_methods: false, ensure_contract: nil, confirmed_by: nil)
      check_selection!(world, candidate)
      profiles = @profiles | Validation.profiles(world.schema, validate)
      contracts = @contracts | Validation.contracts(world.schema, ensure_contract)
      world.transaction(validate: profiles, strict_methods: strict_methods, ensure_contract: contracts) do |draft|
        unless draft.same_facts?(@input)
          error = StaleWorldError.new("修正候補の探索後に World が変更されました。候補を再確認してください",
                                      input_diff: @input.fact_diff(draft))
          return TransactionResult.new(nil, [].freeze, error)
        end
        candidate.edits.each { |edit| edit.apply(draft) }
        confirm_additions(draft, candidate, confirmed_by) unless confirmed_by.nil?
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
      snapshot = world.reason
      @original = snapshot
      if @require_valid
        @violations = Validation.violations(@contracts + @profiles, snapshot)
      elsif @goal
        @violations = Validation.violations(@goal.contracts, snapshot)
      end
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
      # 試行順によって同一プロパティへの追加順や明示型の順序を変えない。
      positions = edits.each_with_index.to_h
      edits = Order.new(@original, violations).prioritize(edits) if @original && edits.size > 1
      1.upto([depth, edits.size].min) do |size|
        if size == 2 && !@candidates.empty?
          # 単独で成功した編集を含む上位集合を列挙しない。
          edits = edits - @candidates.map { |candidate| candidate.edits.first }
        end
        break if size > edits.size

        edits.combination(size) do |changes|
          if @trials >= max_trials || (!policy.ranked? && @candidates.size >= limit)
            @stop = @trials >= max_trials ? :max_trials : :limit
            return
          end
          @trials += 1
          if size > 2 && @candidates.any? { |candidate| (candidate.edits - changes).empty? }
            diagnostics.reject(:superset)
            next
          end

          copy = world.dup
          if @goal
            # 置換や閉鎖解除を伴う場合は、許可された撤回を先に実行する。
            changes.sort_by! { |edit| [edit.is_a?(Edit) ? 0 : 1, positions.fetch(edit)] } if size > 1
            next unless @goal.try_changes(copy, changes, diagnostics)
          else
            changes.each { |edit| edit.apply(copy) }
          end
          begin
            snapshot = copy.reason(previous: @original)
            diagnostics.inferred(snapshot)
          rescue InconsistencyError, ProjectionError => e
            diagnostics.reject(e.is_a?(InconsistencyError) ? :inconsistent : :projection) { e.message }
            next
          end
          if (failure = Validation.violations(@contracts, snapshot).first)
            diagnostics.reject(:contract) { failure.message }
            next
          end

          violations = Validation.violations(@profiles, snapshot)
          # 厳格な探索では業務違反の残る部分集合を枝刈りの根拠にしない。
          if @require_valid && !violations.empty?
            diagnostics.reject(:validation) { violations.first.message }
            next
          end

          @candidates << policy.candidate(changes, snapshot, violations)
        end
      end
    end
  end
end
