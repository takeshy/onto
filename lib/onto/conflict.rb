# frozen_string_literal: true

module Onto
  # 一つの検査で見つかった矛盾。例外の各行と図の起点に同じ文を使う。
  Conflict = Data.define(:evidence) do
    def self.build(kind, subject, message, premises)
      new(Evidence.new(:conflict, subject, kind, message.freeze, premises))
    end

    def kind = evidence.predicate
    def subject = evidence.subject
    def message = evidence.object
    def to_text = evidence.to_text
    def to_mermaid = evidence.to_mermaid

    def to_h
      { kind: kind, subject: subject, message: message, evidence: evidence.to_h }
    end
  end

  class InconsistencyError < StandardError
    attr_reader :conflicts

    def initialize(message = nil, conflicts: [])
      @conflicts = conflicts.freeze
      message ||= conflicts.map(&:message).join("\n") unless conflicts.empty?
      super(message)
    end
  end
end
