# frozen_string_literal: true

module Onto
  # 共通の基準から分岐した明示事実を比較する。適用先は local。
  class Merge
    Conflict = Data.define(:kind, :path, :base, :local, :remote, :message, :evidence)
    attr_reader :changes, :preview, :conflicts, :violations, :method_conflicts

    def initialize(base, local, remote, validate: nil, ensure_contract: nil, strict_methods: false)
      unless [local, remote].all? { |w| w.is_a?(World) && w.schema.equal?(base.schema) }
        raise ArgumentError, "同じスキーマの三つの World が必要です"
      end
      raise ArgumentError, "strict_methods は真偽値で指定してください" unless [true, false].include?(strict_methods)

      @profiles = Validation.profiles(base.schema, validate)
      @contracts = Validation.contracts(base.schema, ensure_contract)
      @strict = strict_methods
      @conflicts = []
      @violations = [].freeze
      @method_conflicts = {}.freeze
      target = local.dup
      combined = Comparison.new(base, target, remote, @conflicts).combine
      inspect_result(target, combined) if combined
      @conflicts.freeze
      freeze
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

      def initialize(base, local, remote, conflicts)
        @schema = base.schema
        @states = [base, local, remote].map(&:frozen_facts)
        @tables = @states.map { |state| FactTable.new(state).entries }
        @conflicts = conflicts
      end

      def combine
        order = record_order
        return unless @conflicts.empty?

        result = order.each_with_index.to_h { |id, index| [["record", id.to_s], index] }
        keys = @tables.map(&:keys).reduce(:|)
        keys.each do |path|
          kind, id, field = path
          next if kind == "record"

          check_closure(id, field) if kind == "value"
          values = read(path)
          value = if kind == "types"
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

      def choose(path, values)
        base, left, right = values
        return right if left == base
        return left if right == base || left == right

        conflict(path.first.to_sym, path, values, "同じ項目に異なる変更があります")
        ABSENT
      end

      def record_order
        lists = @states.map { |state| state.records.keys }
        lists.reduce(:|).each do |id|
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

        conflict(:order, path, lists, "順序を一意に統合できません")
        []
      end

      # 閉鎖の根拠が保証しているのは、その時点の列挙に限られる。
      def check_closure(id, prop)
        paths = [["value", id, prop], ["closed", id, prop], ["citation", id, "closed", prop, nil]]
        values, closed, citations = paths.map { |path| read(path) }
        return if values[1] == values[2]
        return unless [closed, citations].any? do |states|
          (states[1] != states[0] && values[2] != values[0]) ||
            (states[2] != states[0] && values[1] != values[0])
        end

        conflict(:closure, paths[1], values.zip(closed, citations), "列挙の変更と閉鎖の変更が競合しています")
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
