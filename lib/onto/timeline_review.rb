# frozen_string_literal: true

module Onto
  class Timeline
    Event = Data.define(:at, :kind, :fact)
    Failure = Data.define(:at, :violations, :error)
    Report = Data.define(:checked_at, :failures) do
      def valid? = failures.empty?
      def first_failure = failures.first
    end

    class Change < Diff
      attr_reader :events

      def initialize(before, after, events)
        @events = events
        super(before, after)
      end

      def empty? = events.empty? && super

      def explain
        lines = events.map do |event|
          label = event.kind == :start ? "開始" : "終了"
          "#{Timeline.iso(event.at)}  #{label}  #{event.fact.explain}"
        end
        (lines << super).reject(&:empty?).join("\n")
      end
    end

    def diff(from:, to:)
      first = normalize(from)
      last = normalize(to, first)
      raise ArgumentError, "比較の終点が始点より前です" if last < first

      events = boundaries.select { |event| first < event.at && event.at <= last }.freeze
      Change.new(reason(at: first), reason(at: last), events)
    end

    # 同じ時点の変更をまとめ、条件が保たれる限り一つの区間にする。
    def intervals(id, during:, type: nil, status: :entailed, responds_to: nil, provided_by: nil)
      if type.nil? == responds_to.nil?
        raise ArgumentError, "type または responds_to の一方を指定してください"
      end
      @base[Onto.name!(id)]
      unless type.nil?
        raise ArgumentError, "provided_by にはメソッドが必要です" unless provided_by.nil?

        kind = { entailed: :entails, refuted: :refutes, unknown: :unknown }[status]
        raise ArgumentError, "所属の判定が不正です" unless kind

        check = Expectations::Check.build(schema, kind, type)
      else
        raise ArgumentError, "status は型の検索専用です" unless status == :entailed

        check = Expectations::Check.build(schema, :responds_to, responds_to, provided_by)
      end
      check = check.with(id: id)
      points, last = change_points(during)
      result = []
      previous = start = nil
      points.each do |at|
        previous = reason(at: at, previous: previous)
        if check.violation(previous).nil?
          start ||= at
        elsif start
          result << (start...at).freeze
          start = nil
        end
      end
      result << Range.new(start, last, during.exclude_end?).freeze if start
      result.freeze
    end

    # 事実が変化する境界だけを検査する。区間内の不整合も失敗として記録する。
    def validate(contract, during:, validate: nil, strict_methods: false)
      points, = change_points(during)
      contracts = Validation.contracts(schema, contract)
      checks = contracts + Validation.profiles(schema, validate)
      raise ArgumentError, "検査する契約またはプロファイルが必要です" if checks.empty?

      failures = points.filter_map do |at|
        snapshot = reason(at: at, strict_methods: strict_methods)
        violations = Validation.violations(checks, snapshot)
        Failure.new(at, violations, nil) unless violations.empty?
      rescue InconsistencyError, ProjectionError, MethodConflictError => e
        Failure.new(at, [].freeze, e)
      end
      Report.new(points.freeze, failures.freeze)
    end

    private

    def change_points(during)
      unless during.is_a?(Range) && during.begin && during.end
        raise ArgumentError, "期間には始点と終点がある Range が必要です"
      end
      first = normalize(during.begin)
      last = normalize(during.end, first)
      if first > last || (first == last && during.exclude_end?)
        raise ArgumentError, "期間が空です"
      end

      points = [first]
      boundaries.each do |event|
        next if event.at <= first
        break if event.at > last || (during.exclude_end? && event.at == last)

        points << event.at if points.last != event.at
      end
      [points, last]
    end

    def boundaries
      events = []
      facts.each do |fact|
        events << Event.new(fact.valid_from, :start, fact) if fact.valid_from
        events << Event.new(fact.valid_until, :end, fact) if fact.valid_until
      end
      events.sort_by { |event| [event.at, event.kind == :end ? 0 : 1] }
    end
  end
end
