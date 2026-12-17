# frozen_string_literal: true

module Onto
  Annotation = Data.define(:kind, :text, :lang) do
    def self.text(value)
      unless value.is_a?(String) && value.valid_encoding? && value.match?(/[^[:space:]]/)
        raise ArgumentError, "メタデータには空でない文字列が必要です"
      end

      String.new(value).freeze
    end

    def self.language(lang)
      return nil if lang.nil?

      unless (lang.is_a?(Symbol) || lang.is_a?(String)) && /\A[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*\z/.match?(lang.to_s)
        raise ArgumentError, "不正な言語タグです: #{lang.inspect}"
      end

      lang.to_s.downcase.freeze
    end

    def initialize(kind:, text:, lang:)
      super(kind: kind, text: Annotation.text(text), lang: Annotation.language(lang))
    end
  end
end
