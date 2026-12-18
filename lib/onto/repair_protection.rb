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

        @facts = protect_facts.map { |item| Edit.parse(schema, item) }.to_set.freeze
        @options = { protect_types: types, protect_methods: methods, protect_facts: @facts.to_a.freeze }.freeze
      end

      def eligible(edits, diagnostics)
        return edits if @facts.empty?
        missing = @facts - edits.to_set
        missing.each { |edit| diagnostics.exclude(:missing_fact, edit) }
        return [] unless missing.empty?

        edits.reject do |edit|
          if @facts.include?(edit) || (edit.kind == :value && @facts.include?(Edit.new(:closed, edit.id, edit.field, nil)))
            diagnostics.exclude(:protected_fact, edit)
          end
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
    end
    private_constant :Protection
  end
end
