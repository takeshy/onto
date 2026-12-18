# frozen_string_literal: true

module Onto
  # spec のシナリオと本番の契約が同じ三値判定を使う。
  module Expectations
    Check = Data.define(:kind, :id, :field, :argument) do
      EXPECTED_STATUS = { entails: :entailed, refutes: :refuted, unknown: :unknown }.freeze
      VALUE_STATUS = { entails_value: :entailed, refutes_value: :refuted, unknown_value: :unknown }.freeze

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

    def entails(id, type) = expect_type(id, type, :entails)
    def refutes(id, type) = expect_type(id, type, :refutes)
    def unknown(id, type) = expect_type(id, type, :unknown)
    def entails_value(id, prop, value) = expect_value(id, prop, value, :entails_value)
    def refutes_value(id, prop, value) = expect_value(id, prop, value, :refutes_value)
    def unknown_value(id, prop, value) = expect_value(id, prop, value, :unknown_value)

    def responds_to(id, method, provided_by: nil)
      raise ArgumentError, "メソッド名は Symbol で指定してください" unless method.is_a?(Symbol)

      @schema.ancestors_of(provided_by) unless provided_by.nil?
      @checks << Check.new(:responds_to, Onto.name!(id), method, provided_by)
    end

    private

    def expect_value(id, prop, value, kind)
      normalized = ValueMatch.new(@schema, prop, value).expected
      @checks << Check.new(kind, Onto.name!(id), prop, normalized)
    end

    def expect_type(id, type, kind)
      @schema.ancestors_of(type)
      @checks << Check.new(kind, Onto.name!(id), type, nil)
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

      Validation::Report.new(@checks.filter_map { |check| check.violation(snapshot) }.uniq.freeze)
    end
  end

  def self.contract(schema, &block) = Contract.new(schema, &block)
end
