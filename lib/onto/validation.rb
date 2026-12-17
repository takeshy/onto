# frozen_string_literal: true

module Onto
  module Validation
    def self.profiles(schema, input)
      checks(schema, input, Profile)
    end

    def self.contracts(schema, input)
      checks(schema, input, Contract)
    end

    def self.checks(schema, input, kind)
      return [].freeze if input.nil?

      profiles = input.is_a?(Array) ? input.dup : [input]
      unless profiles.all? { |p| p.is_a?(kind) && p.schema.equal?(schema) }
        raise ArgumentError, "同じスキーマの #{kind} が必要です"
      end
      profiles.freeze
    end

    def self.violations(profiles, snapshot)
      profiles.flat_map { |profile| profile.validate(snapshot).violations }.uniq.freeze
    end

    Violation = Data.define(:id, :property, :rule, :value, :message)

    Report = Data.define(:violations) do
      def valid?
        violations.empty?
      end
    end

    class Profile
      attr_reader :schema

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

    Rule = Data.define(:kind, :property, :limit) do
      def check(record, snapshot, issues)
        values = Array(record.props[property])
        case kind
        when :required
          issues << issue(record, nil, ":#{property} の値が必要です。") if values.empty?
        when :min_count, :max_count
          count = values.uniq.size
          if kind == :min_count ? count < limit : count > limit
            issues << issue(record, count, ":#{property} は #{limit} 件#{kind == :min_count ? '以上' : '以下'}必要です。")
          end
        when :required_if
          prop, expected = limit
          if values.empty? && Array(record.props[prop]).include?(expected)
            issues << issue(record, nil, ":#{prop} に #{expected.inspect} がある場合は :#{property} が必要です。")
          end
        when :pattern
          values.each do |value|
            issues << issue(record, value, ":#{property} が #{limit.inspect} に一致しません。") unless limit.match?(value)
          end
        when :min_value, :max_value, :min_length, :max_length
          length = %i[min_length max_length].include?(kind)
          lower = %i[min_length min_value].include?(kind)
          values.each do |value|
            size = length ? value.length : value
            next if lower ? size >= limit : size <= limit

            bound = "#{limit} #{length ? '文字' : ''}#{lower ? '以上' : '以下'}"
            issues << issue(record, value, ":#{property} は #{bound}である必要があります。")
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

      %i[min_value max_value min_count max_count min_length max_length].each do |kind|
        define_method(kind) do |property, limit|
          spec = @schema.property!(property)
          expected = case kind
                     when :min_value, :max_value then :integer
                     when :min_length, :max_length then :string
                     end
          unless (!expected || spec.type == expected) && limit.is_a?(Integer) && (expected == :integer || limit >= 0)
            raise ArgumentError, "#{kind} のプロパティまたは境界値が不正です"
          end
          @rules << Rule.new(kind, property, limit)
        end
      end

      def pattern(property, expression)
        unless @schema.property!(property).type == :string && (expression.is_a?(String) || expression.is_a?(Regexp))
          raise ArgumentError, "pattern には文字列プロパティと正規表現が必要です"
        end
        regex = expression.is_a?(Regexp) ? expression.dup : Regexp.new(expression)
        if (regex.options & (Regexp::EXTENDED | Regexp::MULTILINE | Regexp::NOENCODING)).positive?
          raise ArgumentError, "pattern のフラグは i のみ指定できます"
        end
        @rules << Rule.new(:pattern, property, regex.freeze)
      rescue RegexpError => e
        raise ArgumentError, e.message
      end

      def required_if(property, **condition)
        @schema.property!(property)
        raise ArgumentError, "required_if の条件は一つ指定してください" unless condition.size == 1

        prop, value = condition.first
        expected = ValueMatch.new(@schema, prop, value).expected
        @rules << Rule.new(:required_if, property, [prop, expected].freeze)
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
