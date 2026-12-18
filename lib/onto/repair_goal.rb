# frozen_string_literal: true

module Onto
  class Repairs
    # 仮説に使える事実は明示された集合に限定する。個体や値は生成しない。
    class Goal
      attr_reader :contracts

      def initialize(schema, contract, add, retract)
        @contracts = Validation.contracts(schema, contract)
        raise ArgumentError, "修正の目標となる契約が必要です" if @contracts.empty?

        @add = facts(schema, add)
        @retract = facts(schema, retract) unless retract.nil?
        unless @add.all? { |edit| %i[type value].include?(edit.kind) }
          raise ArgumentError, "追加できるのは :type と :value だけです"
        end
        freeze
      end

      def permissions
        "追加の許可 #{@add.size} 件、撤回の許可 #{@retract ? @retract.size.to_s + ' 件' : '保護対象を除く全件'}"
      end

      def additions(records, edits, diagnostics)
        present = edits.to_set
        @add.filter_map do |edit|
          if !records.key?(edit.id) || present.include?(edit)
            diagnostics.exclude(records.key?(edit.id) ? :already_present : :missing_subject, edit)
            next
          end

          kind = edit.kind == :type ? :add_type : :add_value
          Addition.new(kind, edit.id, edit.field, edit.value)
        end
      end

      def permits?(edit)
        edit.is_a?(Addition) || !@retract || @retract.include?(edit)
      end

      def try_changes(world, changes, diagnostics)
        changes.each do |edit|
          if edit.is_a?(Addition) && !edit.possible?(world)
            diagnostics.reject(:blocked) { edit.explain }
            return false
          end

          edit.apply(world)
        end
        true
      end

      def recheck(world, options)
        world.repairs_for(@contracts, add: @add, retract: @retract, **options)
      end

      private

      def facts(schema, items)
        raise ArgumentError, "候補とする事実は配列で指定してください" unless items.is_a?(Array)

        items.map { |item| Edit.parse(schema, item) }.uniq.freeze
      end
    end

    Addition = Data.define(:kind, :id, :field, :value) do
      def fact
        kind == :add_type ? [:type, id, field].freeze : [:value, id, field, value].freeze
      end

      def possible?(world)
        record = world[id]
        return !record.asserted_types.include?(field) if kind == :add_type
        return false if record.closed?(field)

        current = record.props[field]
        current.nil? || (current.is_a?(Array) && !current.include?(value))
      end

      def apply(world)
        record = world[id]
        return record.assert_type!(field) if kind == :add_type

        current = record.props[field]
        return record.set!(field, value) if current.nil?

        # 通常の一括代入で外れる、既存の各値の出典だけを戻す。
        previous = record.fact_sources
        record.set!(field, current + [value])
        previous.each do |(kind, prop, item), sources|
          record.cite!(kind, prop, item, sources) if kind == :value && prop == field
        end
      end

      def explain
        return ":#{id} に :#{field} への所属を追加" if kind == :add_type

        ":#{id} の :#{field} に #{value.inspect} を追加"
      end
    end

    private

    # 最後の編集後に出典を付ける。確認漏れや余分な指定は取引全体を取り消す。
    def confirm_additions(draft, candidate, sources)
      additions = candidate.edits.grep(Addition)
      raise ArgumentError, "確認する追加事実がありません" if additions.empty?

      if sources.is_a?(Hash) && sources.keys.to_set != additions.map(&:fact).to_set
        raise ArgumentError, "confirmed_by のキーは追加する全事実と一致させてください"
      end
      additions.each do |addition|
        kind, id, field, value = addition.fact
        ids = sources.is_a?(Hash) ? sources.fetch(addition.fact) : sources
        draft[id].cite!(kind, field, value, ids)
      end
    end
  end
end
