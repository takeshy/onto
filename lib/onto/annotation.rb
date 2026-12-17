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

  module Annotations
    def annotate(kind, text, lang)
      entry = Annotation.new(kind, text, lang)
      return if @annotations.include?(entry)

      @annotations.each do |other|
        next unless entry.lang == other.lang

        if kind == other.kind && kind != :alt_label
          raise ArgumentError, ":#{@name} の #{kind} は言語ごとに一つ指定してください"
        end
        if other.text == entry.text && kind != :definition && other.kind != :definition
          raise ArgumentError, ":#{@name} の優先名と別名が重複しています"
        end
      end
      @annotations << entry
    end

    def label(lang = nil)
      localized(:pref_label, lang).first
    end

    def alt_labels(lang = nil)
      localized(:alt_label, lang)
    end

    def definition(lang = nil)
      localized(:definition, lang).first
    end

    def matches_label?(text, tag)
      @annotations.any? do |entry|
        entry.kind != :definition && entry.text == text && (tag.nil? || entry.lang == tag)
      end
    end

    private

    def localized(kind, lang)
      tag = Annotation.language(lang)
      @annotations.filter_map { |entry| entry.text if entry.kind == kind && entry.lang == tag }.freeze
    end
  end
end
