# frozen_string_literal: true

module Onto
  # spec のシナリオと本番の契約が同じ三値判定を使う。
  module Expectations
    Check = Data.define(:kind, :id, :field, :argument) do
      EXPECTED_STATUS = { entails: :entailed, refutes: :refuted, unknown: :unknown }.freeze
      VALUE_STATUS = { entails_value: :entailed, refutes_value: :refuted, unknown_value: :unknown }.freeze

      def self.build(schema, kind, field, argument = nil)
        case kind
        when :responds_to
          raise ArgumentError, "メソッド名は Symbol で指定してください" unless field.is_a?(Symbol)

          schema.ancestors_of(argument) unless argument.nil?
        when *VALUE_STATUS.keys
          argument = ValueMatch.new(schema, field, argument).expected
        else
          schema.ancestors_of(field)
        end
        new(kind, nil, field, argument)
      end

      def rebind(source, target)
        if VALUE_STATUS.key?(kind)
          old = source.property!(field)
          current = target.property!(field)
          if old.type != current.type || old.vocabulary != current.vocabulary
            raise ArgumentError, ":#{field} の型または参照する語彙が変わりました。"
          end
        end
        Check.build(target, kind, field, argument).with(id: id)
      end

      def violation(snapshot)
        unless snapshot.records.key?(id)
          return issue(:missing, ":#{id} が登録されていません。")
        end
        if kind == :responds_to
          return issue(false, ":#{id} で :#{field} を呼び出せません。") unless snapshot[id].respond_to?(field)
          return unless argument

          owner = snapshot.method_providers(id, field).first
          return if owner == argument

          return issue(owner, ":#{id} の :#{field} の提供元は :#{argument} を期待しましたが #{owner.inspect} でした。")
        end

        if (expected = VALUE_STATUS[kind])
          actual = snapshot.classify_value(id, field, argument)
          return if actual == expected

          return issue(actual, ":#{id} の :#{field} に対する #{argument.inspect} は #{expected} を期待しましたが #{actual} でした。")
        end

        actual = snapshot.classify(id, field)
        expected = EXPECTED_STATUS.fetch(kind)
        return if actual == expected

        issue(actual, ":#{id} の :#{field} は #{expected} を期待しましたが #{actual} でした。\n#{snapshot.explain(id, field)}")
      end

      private

      def issue(actual, message)
        Validation::Violation.new(id, field, kind, actual, message.freeze)
      end
    end

    # 定義ブロックは一度だけ実行し、検査時に対象 ID を割り当てる。
    class Group
      def initialize(schema, type, baseline, &block)
        schema.ancestors_of(type)
        unless baseline.nil? || (baseline.is_a?(Snapshot) && baseline.schema.equal?(schema))
          raise ArgumentError, "baseline には同じスキーマの Snapshot が必要です"
        end
        raise ArgumentError, "each_instance_of にブロックが必要です" unless block

        @schema, @type = schema, type
        @protected_ids = (baseline ? baseline.instances_of(type).map(&:id) : []).freeze
        @templates = []
        instance_eval(&block)
        raise ArgumentError, "each_instance_of に期待結果が必要です" if @templates.empty?

        @templates.freeze
        freeze
      end

      def entails(type) = add(:entails, type)
      def refutes(type) = add(:refutes, type)
      def unknown(type) = add(:unknown, type)
      def entails_value(prop, value) = add(:entails_value, prop, value)
      def refutes_value(prop, value) = add(:refutes_value, prop, value)
      def unknown_value(prop, value) = add(:unknown_value, prop, value)
      def responds_to(method, provided_by: nil) = add(:responds_to, method, provided_by)

      def expand(snapshot)
        current = snapshot.instances_of(@type).map(&:id)
        missing = @protected_ids - current
        lost = missing.map { |id| Check.new(:entails, id, @type, nil) }
        lost + (current + missing).flat_map do |id|
          @templates.map { |check| check.with(id: id) }
        end
      end

      def rebind(source, target)
        target.ancestors_of(@type)
        templates = @templates.map { |check| check.rebind(source, target) }.freeze
        # 旧版で保護した ID はそのまま保持する。定義ブロックは再実行しない。
        dup.bind_templates(target, templates)
      end

      protected

      def bind_templates(target, templates)
        @schema, @templates = target, templates
        freeze
      end

      private

      def add(kind, field, argument = nil)
        @templates << Check.build(@schema, kind, field, argument)
      end
    end

    def entails(id, type) = expect(id, :entails, type)
    def refutes(id, type) = expect(id, :refutes, type)
    def unknown(id, type) = expect(id, :unknown, type)
    def entails_value(id, prop, value) = expect(id, :entails_value, prop, value)
    def refutes_value(id, prop, value) = expect(id, :refutes_value, prop, value)
    def unknown_value(id, prop, value) = expect(id, :unknown_value, prop, value)
    def responds_to(id, method, provided_by: nil) = expect(id, :responds_to, method, provided_by)

    def each_instance_of(type, baseline: nil, &block)
      @checks << Group.new(@schema, type, baseline, &block)
    end

    private

    def expect(id, kind, field, argument = nil)
      @checks << Check.build(@schema, kind, field, argument).with(id: Onto.name!(id))
    end

    def checks_for(snapshot)
      @checks.flat_map { |check| check.is_a?(Group) ? check.expand(snapshot) : check }
    end
  end
  private_constant :Expectations

  class Contract
    include Expectations
    attr_reader :schema

    def initialize(schema, &block)
      raise ArgumentError, "contract に定義ブロックが必要です" unless block

      @schema = schema
      @checks = []
      instance_eval(&block)
      raise ArgumentError, "contract に期待結果が必要です" if @checks.empty?

      @checks.freeze
      freeze
    end

    def validate(snapshot)
      unless snapshot.is_a?(Snapshot) && snapshot.schema.equal?(@schema)
        raise ArgumentError, "同じスキーマの Snapshot が必要です"
      end

      Validation::Report.new(checks_for(snapshot).filter_map { |check| check.violation(snapshot) }.uniq.freeze)
    end

    def for_schema(target)
      unless target.is_a?(SchemaMethods) && target.prefix == schema.prefix
        raise ArgumentError, "同じ名前空間のスキーマが必要です"
      end

      migrated = @checks.map { |check| check.rebind(schema, target) }
      Contract.new(target) { @checks.concat(migrated) }
    end
  end

  def self.contract(schema, &block) = Contract.new(schema, &block)
end
