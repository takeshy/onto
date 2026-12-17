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
        check_schema!(snapshot)
        violations = []
        @targets.each do |concept, rules|
          snapshot.instances_of(concept).each do |individual|
            record = snapshot.records.fetch(individual.id)
            rules.each { |rule| rule.check(record, snapshot, violations) }
          end
        end
        Report.new(violations.uniq.freeze)
      end

      def to_shacl(snapshot: nil)
        check_schema!(snapshot) unless snapshot.nil?
        Exporters::Shacl.render(@schema, @targets, snapshot)
      end

      private

      def check_schema!(snapshot)
        unless snapshot.is_a?(Snapshot) && snapshot.schema.equal?(@schema)
          raise ArgumentError, "同じスキーマの Snapshot が必要です"
        end
      end
    end

    Rule = Data.define(:kind, :property, :minimum) do
      def check(record, snapshot, issues)
        values = Array(record.props[property])
        case kind
        when :required
          issues << issue(record, nil, ":#{property} の値が必要です。") if values.empty?
        when :min_value
          values.each do |value|
            next if value >= minimum

            issues << issue(record, value, ":#{property} は #{minimum} 以上である必要があります。")
          end
        when :registered
          values.each do |id|
            issues << issue(record, id, ":#{id} は未登録です。") unless snapshot.records.key?(id)
          end
        when :closed
          issues << issue(record, nil, ":#{property} が未閉鎖です。") unless record.closed?(property)
        end
      end

      private

      def issue(record, value, message)
        Violation.new(record.id, property, kind, value, message.freeze)
      end
    end

    # 許可した語の集合を Ruby の検査と SHACL の sh:in で共有する。
    TermRule = Data.define(:kind, :property, :terms) do
      def check(record, snapshot, issues)
        vocab = snapshot.schema.vocabulary(snapshot.schema.property!(property).vocabulary)
        Array(record.props[property]).each do |value|
          term = vocab[value]
          next if terms.include?(term)

          if kind == :current_terms
            message = ":#{property} の :#{value} は非推奨です。"
            message += "後継語は :#{term.replacement.name} です。" if term.replacement
          else
            message = ":#{property} では :#{value} を使用できません。"
          end
          issues << Violation.new(record.id, property, kind, value, message.freeze)
        end
      end
    end

    class Rules
      def initialize(schema, rules)
        @schema, @rules = schema, rules
      end

      def required(property)
        @schema.property!(property)
        @rules << Rule.new(:required, property, nil)
      end

      def min_value(property, minimum)
        unless @schema.property!(property).type == :integer && minimum.is_a?(Integer)
          raise ArgumentError, "min_value には整数プロパティと整数の下限が必要です"
        end

        @rules << Rule.new(:min_value, property, minimum)
      end

      def registered(property)
        @schema.object_property!(property)
        @rules << Rule.new(:registered, property, nil)
      end

      def closed(property)
        @schema.object_property!(property)
        @rules << Rule.new(:closed, property, nil)
      end

      def current_terms(property)
        terms = vocabulary_for(property).terms.values.reject(&:deprecated?)
        @rules << TermRule.new(:current_terms, property, terms.to_set.freeze)
      end

      def allowed_terms(property, *values, include_narrower: false)
        vocab = vocabulary_for(property)
        raise ArgumentError, "許可する語を一つ以上指定してください" if values.empty?

        terms = values.flat_map do |value|
          match = ValueMatch.new(@schema, property, value, include_narrower: include_narrower)
          match.candidates.map { |name| vocab[name] }
        end
        @rules << TermRule.new(:allowed_terms, property, terms.to_set.freeze)
      end

      private

      def vocabulary_for(property)
        name = @schema.property!(property).vocabulary
        raise ArgumentError, ":#{property} は語彙プロパティではありません" unless name

        @schema.vocabulary(name)
      end
    end
  end
end
