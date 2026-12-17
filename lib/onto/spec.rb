# frozen_string_literal: true

module Onto
  class SpecFailure < StandardError; end

  # テストランナーには依存せず、シナリオごとに独立した世界を一度だけ推論する。
  class Spec
    Result = Data.define(:scenarios, :assertions)

    def initialize(schema)
      @schema = schema
      @scenarios = @assertions = 0
    end

    def scenario(name, &block)
      raise ArgumentError, "scenario にブロックが必要です" unless block

      trial = Scenario.new(@schema.new_world)
      trial.instance_eval(&block)
      @assertions += trial.verify(name)
      @scenarios += 1
    end

    def result
      raise ArgumentError, "scenario が必要です" if @scenarios.zero?

      Result.new(@scenarios, @assertions)
    end

    class Scenario
      attr_reader :world

      def initialize(world)
        @world = world
        @checks = []
      end

      def individual(id, type: [], &block) = world.individual(id, type: type, &block)
      def entails(id, type) = expect_type(id, type, :entailed)
      def refutes(id, type) = expect_type(id, type, :refuted)
      def unknown(id, type) = expect_type(id, type, :unknown)

      def responds_to(id, method)
        @checks << lambda do |snapshot|
          next if snapshot[id].respond_to?(method)

          ":#{id} で :#{method} を呼び出せません。"
        end
      end

      def inconsistent
        @inconsistent = true
      end

      def verify(name)
        if @inconsistent && !@checks.empty?
          raise ArgumentError, "#{name} で inconsistent と所属・メソッドの検査は併用できません"
        end
        raise ArgumentError, "#{name} に期待結果が必要です" if !@inconsistent && @checks.empty?

        begin
          snapshot = world.reason
        rescue InconsistencyError => e
          return 1 if @inconsistent

          raise SpecFailure, "#{name} で予期しない不整合が発生しました。\n#{e.message}"
        end
        raise SpecFailure, "#{name} で期待した不整合が起きませんでした。" if @inconsistent

        errors = @checks.filter_map { |check| check.call(snapshot) }
        raise SpecFailure, [name, *errors].join("\n") unless errors.empty?

        @checks.size
      end

      private

      def expect_type(id, type, expected)
        @checks << lambda do |snapshot|
          actual = snapshot.classify(id, type)
          next if actual == expected

          ":#{id} の :#{type} は #{expected} を期待しましたが #{actual} でした。\n#{snapshot.explain(id, type)}"
        end
      end
    end
  end

  def self.spec(schema, &block)
    raise ArgumentError, "spec にブロックが必要です" unless block

    suite = Spec.new(schema)
    suite.instance_eval(&block)
    suite.result
  end
end
