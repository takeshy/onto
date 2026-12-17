# frozen_string_literal: true

module Onto
  # 出典は明示した事実ごとに保持する。根拠の木には参照した出典だけを含める。
  module FactSources
    attr_reader :fact_sources

    def retract_source!(source)
      @registry.fetch(source)
      unsupported = []
      remaining = @fact_sources.dup
      @fact_sources.each do |key, ids|
        next unless ids.include?(source)

        if ids.size > 1
          remaining[key] = (ids - [source]).freeze
        else
          remaining.delete(key)
          unsupported << key
        end
      end
      @fact_sources = remaining.freeze
      unsupported.each do |kind, field, value|
        # 列挙が欠けた時点で、元の一覧の完全性も使えなくなる。
        open_property!(field) if kind == :value && closed?(field)
        Repairs::Edit.new(kind, id, field, value).apply_record(self)
      end
      self
    end

    def source_evidence(kind, field, value = nil)
      return [] if @fact_sources.empty?

      ids = @fact_sources[[kind, field, value]]
      return [] unless ids

      ids.map { |id| Evidence.new(:source, id, :source, @registry.fetch(id)) }
    end

    # 読み込み・移行時にも、存在しない事実への出典の紐付けは拒否する。
    def cite!(kind, field, value, source)
      if %i[value negative].include?(kind)
        value = ValueMatch.new(@schema, field, value).expected
      end
      present = case kind
                when :type then value.nil? && @asserted_types.include?(field)
                when :not_a then value.nil? && @negative_types.include?(field)
                when :closed then value.nil? && closed?(field)
                when :value then Array(@props[field]).include?(value)
                when :negative then @negative_assertions.include?([field, value])
                end
      raise ArgumentError, "出典に対応する明示した事実がありません" unless present

      attach_sources(kind, field, value, source_ids(source))
    end

    private

    # 配列の一括代入でも出典 Hash のコピーは一度で済ませる。
    def replace_value_sources(prop, value, ids)
      return if @fact_sources.empty? && !ids

      updated = @fact_sources.dup
      Array(@props[prop]).each { |old| updated.delete([:value, prop, old]) }
      updated.delete([:closed, prop, nil]) unless @props[prop] == value
      Array(value).each { |item| updated[[:value, prop, item].freeze] = ids } if ids
      @fact_sources = updated.freeze
    end

    def source_ids(source)
      ids = Array(source).uniq
      raise ArgumentError, "出典を指定してください" if ids.empty?

      ids.each do |id|
        raise ArgumentError, "未登録の出典 #{id.inspect}" unless @registry.key?(id)
      end
      ids.sort.freeze
    end

    def attach_sources(kind, field, value, ids)
      key = [kind, field, value].freeze
      old = @fact_sources[key]
      ids = (old | ids).sort.freeze if old
      @fact_sources = @fact_sources.merge(key => ids).freeze
    end

    def forget_sources(kind, field, value = nil)
      return if @fact_sources.empty?

      key = [kind, field, value]
      @fact_sources = @fact_sources.except(key).freeze if @fact_sources.key?(key)
    end
  end
end
