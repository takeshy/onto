# frozen_string_literal: true

module Onto
  # 事実の仮編集とスキーマの変更に共通する、再推論の結果。
  class Preview
    Issue = Data.define(:stage, :id, :field, :message) do
      def explain
        [id&.inspect, field&.inspect, message].compact.join("  ")
      end
    end

    attr_reader :before, :issues, :snapshot, :diff, :conflicts
    alias after snapshot

    def initialize(source, comparison: nil)
      @before = source
      @issues = []
      @conflicts = [].freeze
      # 編集ブロック自体の例外は呼び出し側へ返す。
      world = yield
      @snapshot = reason(world) if @issues.empty?
      @diff = Diff.new(source, @snapshot, comparison: comparison) if source && @snapshot
      @issues.freeze
      freeze
    end

    def success?
      issues.empty?
    end

    def explain
      success? ? diff&.explain.to_s : issues.map(&:explain).join("\n")
    end

    private

    def issue(stage, id, field, message)
      @issues << Issue.new(stage, id, field, message.freeze)
    end

    def reason(world)
      world.reason
    rescue InconsistencyError, ArgumentError => e
      @conflicts = e.conflicts if e.is_a?(InconsistencyError)
      issue(:reasoning, nil, nil, e.message)
      nil
    end
  end
end
