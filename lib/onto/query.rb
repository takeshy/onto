# frozen_string_literal: true

module Onto
  module Query
    def instances_of(concept)
      schema.ancestors_of(concept)
      individuals.values.select { |item| instance_of?(item.id, concept) }.freeze
    end

    # 登録前の参照先も ID で検索できる。結果は参照元ごとに一度だけ返す。
    def subjects(property, value)
      spec = schema.property!(property)
      raise ArgumentError, "検索値は一つ指定してください" if value.nil? || value.is_a?(Array)

      expected = Array(spec.normalize(value)).first
      records.each_key.filter_map do |id|
        self[id] if Array(property_value(id, property)).include?(expected)
      end.freeze
    end
  end
end
