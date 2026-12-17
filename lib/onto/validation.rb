# frozen_string_literal: true

module Onto
  module Validation
    Violation = Data.define(:id, :property, :rule, :value, :message)

    Report = Data.define(:violations) do
      def valid?
        violations.empty?
      end
    end

    class Profile
      def initialize(schema, &block)
        @schema = schema
        @targets = {}
        instance_eval(&block)
        @targets.each_value(&:freeze)
        @targets.freeze
        freeze
      end

      def target(concept, &block)
        @schema.ancestors_of(concept)
        rules = (@targets[concept] ||= [])
        Rules.new(@schema, rules).instance_eval(&block)
      end

      def validate(snapshot)
        unless snapshot.is_a?(Snapshot) && snapshot.schema.equal?(@schema)
          raise ArgumentError, "同じスキーマの Snapshot が必要です"
        end

        violations = []
        @targets.each do |concept, rules|
          snapshot.instances_of(concept).each do |individual|
            record = snapshot.records.fetch(individual.id)
            rules.each { |rule| rule.call(record, snapshot, violations) }
          end
        end
        Report.new(violations.uniq.freeze)
      end
    end

    class Rules
      def initialize(schema, rules)
        @schema, @rules = schema, rules
      end

      def required(property)
        @schema.property!(property)
        @rules << lambda do |record, _, issues|
          if Array(record.props[property]).empty?
            issues << Violation.new(record.id, property, :required, nil, ":#{property} の値が必要です。".freeze)
          end
        end
      end

      def min_value(property, minimum)
        unless @schema.property!(property).type == :integer && minimum.is_a?(Integer)
          raise ArgumentError, "min_value には整数プロパティと整数の下限が必要です"
        end

        @rules << lambda do |record, _, issues|
          Array(record.props[property]).each do |value|
            next if value >= minimum

            message = ":#{property} は #{minimum} 以上である必要があります。"
            issues << Violation.new(record.id, property, :min_value, value, message.freeze)
          end
        end
      end

      def registered(property)
        @schema.object_property!(property)
        @rules << lambda do |record, snapshot, issues|
          Array(record.props[property]).each do |id|
            next if snapshot.records.key?(id)

            issues << Violation.new(record.id, property, :registered, id, ":#{id} は未登録です。".freeze)
          end
        end
      end

      def closed(property)
        @schema.object_property!(property)
        @rules << lambda do |record, _, issues|
          unless record.closed?(property)
            issues << Violation.new(record.id, property, :closed, nil, ":#{property} が未閉鎖です。".freeze)
          end
        end
      end
    end
  end
end
