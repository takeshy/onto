# frozen_string_literal: true

module Onto
  # 共通の基準から分岐した明示事実を比較する。適用先は local。
  class Merge
    Conflict = Data.define(:kind, :path, :base, :local, :remote, :message, :evidence) do
      def selectable? = !path.empty?
    end
    SIDES = { base: 0, local: 1, remote: 2 }.freeze
    private_constant :SIDES
    attr_reader :changes, :preview, :conflicts, :violations, :method_conflicts

    def initialize(base, local, remote, validate: nil, ensure_contract: nil, strict_methods: false)
      unless [local, remote].all? { |w| w.is_a?(World) && w.schema.equal?(base.schema) }
        raise ArgumentError, "同じスキーマの三つの World が必要です"
      end
      raise ArgumentError, "strict_methods は真偽値で指定してください" unless [true, false].include?(strict_methods)

      @profiles = Validation.profiles(base.schema, validate)
      @contracts = Validation.contracts(base.schema, ensure_contract)
      @strict = strict_methods
      @inputs = [base, local, remote].map(&:dup).freeze
      compare({}.freeze)
    end

    # 選択済みの項目は引き継ぐ。論理矛盾や検証違反を選択で無効化しない。
    def resolve
      raise ArgumentError, "resolve に選択ブロックが必要です" unless block_given?

      choices = @choices.dup
      conflicts.each do |conflict|
        next unless conflict.selectable?

        side = yield conflict
        next if side.nil?

        choices[conflict.path] = SIDES.fetch(side) do
          raise ArgumentError, "選択は :base、:local、:remote、保留は nil で指定してください"
        end
      end
      return self if choices == @choices

      dup.compare(choices.freeze)
    end

    def success? = conflicts.empty?

    def explain
      success? ? changes.explain : conflicts.map(&:message).join("\n")
    end

    def apply_to(world, validate: nil, ensure_contract: nil, strict_methods: false)
      raise ArgumentError, "マージと編集ブロックは同時に指定できません" if block_given?
      raise ArgumentError, "競合のあるマージは適用できません" unless success?
      raise ArgumentError, "strict_methods は真偽値で指定してください" unless [true, false].include?(strict_methods)

      schema = changes.before.schema
      changes.apply_to(world, validate: @profiles | Validation.profiles(schema, validate),
                       ensure_contract: @contracts | Validation.contracts(schema, ensure_contract),
                       strict_methods: @strict || strict_methods)
    end

    protected

    def compare(choices)
      @choices = choices
      @conflicts = []
      @violations = [].freeze
      @method_conflicts = {}.freeze
      @changes = @preview = nil
      combined = Comparison.new(@inputs, @conflicts, choices).combine
      inspect_result(@inputs[1], combined) if combined
      @conflicts.freeze
      @inputs = nil unless @conflicts.any?(&:selectable?)
      freeze
    end

    private

    def inspect_result(target, combined)
      before = begin
        target.reason
      rescue InconsistencyError, ProjectionError
        nil # 元の不整合をマージで解消する場合もある。
      end
      @preview = Preview.new(before) { combined }
      unless @preview.success?
        @preview.conflicts.each { |c| problem(:logical, c.message, c.evidence) }
        problem(:projection, @preview.explain) if @conflicts.empty?
        return
      end

      snapshot = @preview.snapshot
      @violations = Validation.violations(@profiles + @contracts, snapshot)
      violations.each { |v| problem(:validation, v.message) }
      @method_conflicts = snapshot.method_conflicts if @strict
      problem(:method, MethodConflictError.new(method_conflicts).message) unless method_conflicts.empty?
      @changes = target.fact_diff(combined) if success?
    end

    def problem(kind, message, evidence = nil)
      @conflicts << Conflict.new(kind, [].freeze, nil, nil, nil, message.freeze, evidence)
    end

    class Comparison
      ABSENT = FactDiff::UNSET

      def initialize(inputs, conflicts, choices)
        @choices = choices
        @schema = inputs.first.schema
        @states = inputs.map(&:frozen_facts)
        @tables = @states.map { |state| FactTable.new(state).entries }
        @conflicts = conflicts
      end

      def combine
        order = record_order
        return unless @conflicts.empty?

        result = order.each_with_index.to_h { |id, index| [["record", id.to_s], index] }
        keys = @tables.map(&:keys).reduce(:|)
        # 値と閉鎖の競合を先に確定し、関連する出典は同じ側から採る。
        @bundles = {}
        keys.each do |kind, id, prop|
          next unless kind == "value" && !@choices.key?(["record", id])

          check_property(id, prop)
        end
        keys.each do |path|
          kind, id, field = path
          next if kind == "record"

          values = read(path)
          side = selected_side(path)
          value = if side
                    values.fetch(side)
                  elsif kind == "types"
                    names = combine_order(path, values.map { |v| v.equal?(ABSENT) ? [] : v })
                    names.empty? ? ABSENT : names
                  else
                    choose(path, values)
                  end
          result[path] = value unless value.equal?(ABSENT)
        end
        return unless @conflicts.empty?

        begin
          FactTable.restore(@schema, result)
        rescue ArgumentError => e
          conflict(:invalid, [], [nil, nil, nil], e.message)
          nil
        end
      end

      private

      def read(path) = @tables.map { |table| table.fetch(path, ABSENT) }

      def selected_side(path)
        kind, id, field, prop = path
        unless %w[source same different].include?(kind)
          record = @choices[["record", id]]
          return record if record
        end
        if %w[value closed].include?(kind)
          @bundles[[id, field]]
        elsif kind == "citation" && %w[value closed].include?(field)
          @bundles[[id, prop]] || @choices[path]
        end
      end

      def choose(path, values)
        return values.fetch(@choices[path]) if @choices.key?(path)

        base, left, right = values
        return right if left == base
        return left if right == base || left == right

        conflict(path.first.to_sym, path, values, "同じ項目に異なる変更があります")
        ABSENT
      end

      def record_order
        lists = @states.map { |state| state.records.keys }
        lists.reduce(:|).each do |id|
          if (side = @choices[["record", id.to_s]])
            # 削除を選んだ個体は順序からも除外。残す場合は削除側の位置を補う。
            lists.each do |list|
              if !@states[side].records.key?(id)
                list.delete(id)
              elsif !list.equal?(lists.first) && !list.include?(id)
                list.insert([lists.first.index(id), list.size].min, id)
              end
            end
            next
          end

          base, left, right = @states.map { |state| state.records[id] }
          if !base && left && right && !Record.same_facts?(left, right)
            conflict(:concurrent_add, ["record", id.to_s], [base, left, right], "同じ ID に異なる個体を追加しています")
          elsif base && (!!left != !!right) && !Record.same_facts?(base, left || right)
            conflict(:delete_edit, ["record", id.to_s], [base, left, right], "個体の削除と編集が競合しています")
          end
        end
        combine_order(["records"], lists)
      end

      # 集合の独立した追加・削除は統合する。両側での末尾追加は local を先にする。
      def combine_order(path, lists)
        base, left, right = lists
        return right if left == base
        return left if right == base || left == right

        keep = base & left & right
        left = left - (base - keep)
        right = right - (base - keep)
        return right if left == keep
        return left if right == keep || left == right
        if left.take(keep.size) == keep && right.take(keep.size) == keep
          merged = left | right
          return merged if (merged & right) == right
        end

        if (side = @choices[path])
          members = left | right
          return (lists[side] & members) | members
        end

        conflict(:order, path, lists, "順序を一意に統合できません")
        []
      end

      # 閉鎖の根拠が保証しているのは、その時点の列挙に限られる。
      def check_property(id, prop)
        paths = [["value", id, prop], ["closed", id, prop], ["citation", id, "closed", prop, nil]]
        values, closed, citations = paths.map { |path| read(path) }
        return if values[1] == values[2]

        closure = [closed, citations].any? do |states|
          (states[1] != states[0] && values[2] != values[0]) ||
            (states[2] != states[0] && values[1] != values[0])
        end
        return unless closure || (values[1] != values[0] && values[2] != values[0])

        path = closure ? paths[1] : paths[0]
        # 未選択なら仮に基準側を読み、同じ一覧の競合を重複報告しない。
        @bundles[[id, prop]] = @choices.fetch(path) do
          if closure
            conflict(:closure, path, values.zip(closed, citations), "列挙の変更と閉鎖の変更が競合しています")
          else
            conflict(:value, path, values, "同じ項目に異なる変更があります")
          end
          0
        end
      end

      def conflict(kind, path, values, reason)
        text = path.empty? ? reason : "#{path.inspect}  #{reason}"
        @conflicts << Conflict.new(kind, immutable(path), *immutable(values), text.freeze, nil)
      end

      def immutable(value)
        value.is_a?(Array) ? value.map { |item| immutable(item) }.freeze : value.freeze
      end
    end
    private_constant :Comparison
  end
end
