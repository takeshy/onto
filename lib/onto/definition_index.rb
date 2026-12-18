# frozen_string_literal: true

module Onto
  # 値が未知なら成立も反証もしない定義だけを、値から逆引きする。
  class DefinitionIndex
    attr_reader :definitions, :size_rules, :universal_rules

    def initialize(concepts, properties)
      @size_rules, @universal_rules = {}, {}
      concepts.each do |meta|
        sizes = meta.requirements.select { |rule| Axioms::Filler.counted?(rule) }
        @size_rules[meta.name] = sizes.freeze unless sizes.empty?
        rules = meta.requirements.grep(Axioms::Universal)
        @universal_rules[meta.name] = rules.freeze unless rules.empty?
      end
      @size_rules.freeze
      @universal_rules.freeze
      @definitions = concepts.select { |meta| !meta.axioms.empty? || meta.refutable? }.freeze
      @mixed = concepts.any? { |meta| meta.requirements.any? { |rule| Axioms::Filler.mixed?(rule) } }
      # 全称のデータ範囲は値が未登録でも has_value の反例になる。
      bounded = properties.values.select { |spec| spec.literal? && spec.functional }.map(&:name).to_set
      @definitions.each do |meta|
        meta.requirements.each do |rule|
          bounded << rule.prop if rule.is_a?(Axioms::DataValuesFrom) && !rule.some?
          bounded << rule.prop if rule.is_a?(Axioms::DataCardinality) && rule.maximum
        end
      end

      @by_value, @always = {}, []
      @definitions.each_with_index do |meta, i|
        rule = meta.requirements.first
        if meta.requirements.size == 1 && rule.instance_of?(Axioms::HasValue) &&
           !rule.reference && !bounded.include?(rule.prop)
          values = (@by_value[rule.prop] ||= {})
          rule.candidates.each { |value| (values[value] ||= []) << i }
        else
          @always << i
        end
      end
      @by_value.each_value { |values| values.each_value(&:freeze).freeze }
      @by_value.freeze
      @always.freeze
      @indexed = !@mixed && @definitions.size - @always.size >= 2
      freeze
    end

    def mixed? = @mixed

    def candidates(record, relations)
      return @definitions unless @indexed

      selected = @always.dup
      collect(selected, record.props)
      collect(selected, relations.inferred(record.id))
      relations.negatives.data_edges(record.id)&.each do |edge|
        matches = @by_value.dig(edge.predicate, edge.object)
        selected.concat(matches) if matches
      end
      # 複数値や下位語で重複しても一度だけ、根拠の選択順を変えずに判定する。
      if selected.size > 1
        selected.uniq!
        selected.sort!
      end
      selected.map! { |i| @definitions[i] }
    end

    private

    def collect(selected, properties)
      properties.each do |prop, raw|
        values = @by_value[prop]
        next unless values

        Array(raw).each do |value|
          matches = values[value]
          selected.concat(matches) if matches
        end
      end
    end
  end
end
