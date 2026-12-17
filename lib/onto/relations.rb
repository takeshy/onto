# frozen_string_literal: true

module Onto
  # 関係規則は型に依存しない。明示した辺とその逆を揃え、推移的な経路を探索する。
  class Relations
    EMPTY = {}.freeze
    private_constant :EMPTY

    def initialize(schema, records)
      @inferred = {}
      @values = {}
      @proofs = {}
      graph = {}
      schema.properties.each_value do |spec|
        graph[spec.name] = {} if spec.transitive || schema.inverses.key?(spec.name)
      end
      unless graph.empty?
        collect_edges(graph, records)
        add_inverses(graph, schema.inverses)
        graph.each do |prop, edges|
          expand_paths(prop, edges) if schema.property!(prop).transitive
        end
        add_inverses(graph, schema.inverses)
        store_results(graph, schema, records)
      end
      @inferred.each_value(&:freeze)
      @inferred.freeze
      @values.freeze
      @proofs.freeze
      freeze
    end

    def inferred(id)
      @inferred.fetch(id, EMPTY)
    end

    def value(record, prop)
      return record.props[prop] if @values.empty?

      @values.fetch([record.id, prop]) { record.props[prop] }
    end

    def proof(id, prop, value)
      @proofs[[id, prop, value]]
    end

    private

    def collect_edges(graph, records)
      records.each do |id, record|
        record.props.each do |prop, raw|
          next unless graph.key?(prop)

          targets = (graph[prop][id] ||= {})
          Array(raw).each { |value| targets[value] ||= Evidence.new(:value, id, prop, value) }
        end
      end
    end

    def add_inverses(graph, inverses)
      inverses.each do |prop, inverse|
        # 自己逆関係でも走査中のハッシュにキーを追加しない。
        graph[prop].keys.each do |source|
          graph[prop][source].each do |target, edge|
            reverse = (graph[inverse][target] ||= {})
            reverse[source] ||= Evidence.new(:inverse, target, inverse, source, [edge])
          end
        end
      end
    end

    def expand_paths(prop, edges)
      direct = edges.transform_values(&:dup)
      edges.each do |source, reached|
        queue = reached.keys
        queue.each do |middle|
          direct.fetch(middle, EMPTY).each do |target, edge|
            next if reached.key?(target)

            reached[target] = Evidence.new(:transitive, source, prop, target, [reached.fetch(middle), edge])
            queue << target
          end
        end
      end
    end

    def store_results(graph, schema, records)
      graph.each do |prop, edges|
        spec = schema.property!(prop)
        edges.each do |id, targets|
          next unless records.key?(id)

          raw = records.fetch(id).props[prop]
          extra = (targets.keys - Array(raw)).sort
          next if extra.empty?

          (@inferred[id] ||= {})[prop] = extra.freeze
          extra.each { |value| @proofs[[id, prop, value]] = targets.fetch(value) }
          values = Array(raw) + extra
          as_array = spec.multiple || raw.is_a?(Array) || values.size > 1
          @values[[id, prop]] = as_array ? values.freeze : values.first
        end
      end
    end
  end
end
