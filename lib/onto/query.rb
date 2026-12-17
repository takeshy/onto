# frozen_string_literal: true

module Onto
  module Query
    # 有向辺を幅優先で探索する。経路には各辺の導出根拠も含める。
    def shortest_path(from, to, via: nil, inferred: true)
      records.fetch(from)
      Onto.name!(to)
      props = via.nil? ? nil : Array(via)
      props&.each { |name| schema.object_property!(name) }
      queue = [from]
      previous = { from => nil }
      queue.each do |source|
        break if source == to
        next unless (record = records[source])

        names = record.props.keys
        names |= inferred_properties(source).keys if inferred
        names.sort.each do |prop|
          next unless schema.property!(prop).object? && (!props || props.include?(prop))

          values = inferred ? property_value(source, prop) : record.props[prop]
          Array(values).sort.each do |target|
            next if previous.key?(target)

            previous[target] = relation_evidence(source, prop, target)
            queue << target
          end
        end
      end
      return unless previous.key?(to)

      path = []
      while (edge = previous[to])
        path << edge
        to = edge.subject
      end
      path.reverse.freeze
    end

    def instances_of(concept)
      schema.ancestors_of(concept)
      individuals.values.select { |item| instance_of?(item.id, concept) }.freeze
    end

    # 登録前の参照先も ID で検索できる。結果は参照元ごとに一度だけ返す。
    def subjects(property, value, include_narrower: false)
      match = ValueMatch.new(schema, property, value, include_narrower: include_narrower)
      records.each_key.filter_map do |id|
        self[id] unless match.witness(self, id).nil?
      end.freeze
    end
  end
end
