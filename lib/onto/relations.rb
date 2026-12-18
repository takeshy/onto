# frozen_string_literal: true

module Onto
  # 展開済みのグラフから明示した値と推論した値を区別して投影する。
  class Relations
    attr_reader :unregistered_ranges, :functional_groups, :inverse_functional_sources, :negatives

    EMPTY = {}.freeze
    private_constant :EMPTY

    def initialize(schema, records, required: [], identity: Identity.new, denied: [])
      @inferred = {}
      @values = {}
      @proofs = {}
      @unregistered_ranges = []
      @functional_groups = []
      closure = RelationClosure.new(schema, identity)
      graph = closure.expand(records, required, denied)
      @negatives = closure.negatives(records, denied)
      @inverse_functional_sources = closure.inverse_functional_sources
      store_results(graph, schema, records)
      @functional_groups.freeze
      @unregistered_ranges.freeze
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

    def store_results(graph, schema, records)
      graph.each do |prop, edges|
        spec = schema.property!(prop)
        edges.each do |id, targets|
          @functional_groups << targets.values.freeze if spec.object? && spec.functional && targets.size > 1
          unless records.key?(id)
            # 未登録の始点は投影しない。登録済みの終点に対する range は有効。
            if spec.range
              targets.each { |target, edge| @unregistered_ranges << edge if records.key?(target) }
            end
            next
          end

          raw = records.fetch(id).props[prop]
          extra = targets.keys - Array(raw)
          next if extra.empty?

          if spec.type == :boolean
            extra.sort_by! { |value| value ? 1 : 0 }
          else
            extra.sort!
          end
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
