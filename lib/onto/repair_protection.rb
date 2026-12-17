# frozen_string_literal: true

module Onto
  class Repairs
    # 明示事実は撤回前、型と振る舞いは再推論後に検査する。
    class Protection
      attr_reader :options, :contract

      def initialize(schema, protect_types: {}, protect_methods: {}, protect_facts: [])
        types = requirements(protect_types)
        methods = requirements(protect_methods)
        unless types.empty? && methods.empty?
          @contract = Onto.contract(schema) do
            types.each { |id, names| names.each { |type| entails(id, type) } }
            methods.each { |id, names| names.each { |name| responds_to(id, name) } }
          end
        end
        raise ArgumentError, "protect_facts は配列で指定してください" unless protect_facts.is_a?(Array)

        @facts = protect_facts.map { |item| normalize(schema, item) }.to_set.freeze
        @options = { protect_types: types, protect_methods: methods, protect_facts: @facts.to_a.freeze }.freeze
      end

      def eligible(edits)
        return edits if @facts.empty?
        return [] unless @facts.subset?(edits.to_set)

        edits.reject do |edit|
          @facts.include?(edit) ||
            (edit.kind == :value && @facts.include?(Edit.new(:closed, edit.id, edit.field, nil)))
        end
      end

      private

      def requirements(input)
        raise ArgumentError, "保護対象は個体 ID ごとの Hash で指定してください" unless input.is_a?(Hash)

        input.to_h do |id, names|
          unless names.is_a?(Array) && !names.empty? && names.all? { |name| name.is_a?(Symbol) }
            raise ArgumentError, "保護する名前は Symbol の配列で指定してください"
          end
          [Onto.name!(id), names.uniq.freeze]
        end.freeze
      end

      def normalize(schema, item)
        parts = item.is_a?(Edit) ? item.deconstruct : item
        unless parts.is_a?(Array) && (3..4).cover?(parts.length)
          raise ArgumentError, "保護する事実には種別、個体 ID、項目、必要に応じて値を指定してください"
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
        Edit.new(kind, id, field, value)
      end
    end
    private_constant :Protection
  end
end
