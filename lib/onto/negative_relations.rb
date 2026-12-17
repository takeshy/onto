# frozen_string_literal: true

module Onto
  # 正の辺を展開した後で、根拠のある否定だけを伝える。未登録の辺は否定しない。
  class NegativeRelations
    attr_reader :conflicts

    def initialize(schema, identity, records, graph, ids, denied = [])
      @proofs, @differences, @conflicts = {}, {}, []
      check_reflexive_axioms(schema) if ids&.empty?
      @queue = []
      records.each_value do |record|
        record.negative_assertions.each do |prop, value|
          add(record.id, prop, value, :negative_assertion, record.source_evidence(:negative, prop, value))
        end
      end
      denied.each { |id, prop, value, proof| add(id, prop, value, :denied_value, [proof]) }
      schema.properties.each_value do |spec|
        next unless spec.irreflexive || spec.asymmetric

        prop = spec.name
        kind = spec.irreflexive ? :irreflexive : :asymmetric
        ids.each { |id| add(id, prop, id, kind) }
        next unless spec.asymmetric

        graph.fetch(prop).each do |id, targets|
          targets.each { |value, edge| add(value, prop, id, :asymmetric, [edge]) }
        end
      end
      schema.disjoint_property_pairs.each do |pair|
        [pair, pair.reverse].uniq.each do |prop, other|
          graph.fetch(prop).each do |id, targets|
            targets.each { |value, edge| add(id, other, value, :disjoint_property, [edge]) }
          end
        end
      end
      @data_edges = {}
      unless @queue.empty?
        propagate(schema, identity)
        compare(schema, graph)
      end
      @data_edges.each_value(&:freeze).freeze
      @queue = nil
      @proofs.freeze
      @differences.freeze
      @conflicts.freeze
      freeze
    end

    def data_edges(id) = @data_edges[id]

    def proof(id, prop, value)
      @proofs[[id, prop, value]] unless @proofs.empty?
    end

    def difference(left, right)
      @differences[[left, right].sort] unless @differences.empty?
    end

    private

    # OWL の個体領域は空でない。登録が 0 件でも反射性と自己辺の禁止は両立しない。
    def check_reflexive_axioms(schema)
      required = {}
      schema.properties.each_value do |spec|
        next unless spec.reflexive

        schema.super_properties_of(spec.name).each do |prop|
          required[prop] ||= Evidence.new(:reason, spec.name, :reflexive,
                                           ":#{spec.name} の反射性により :#{prop} に自己参照が必要です。".freeze)
        end
      end
      required.each do |prop, proof|
        spec = schema.property!(prop)
        next unless spec.irreflexive || spec.asymmetric

        cause = spec.irreflexive ? "非反射性" : "非対称性"
        denial = Evidence.new(:reason, prop, :negative_property, ":#{prop} の#{cause}は自己参照を禁じます。".freeze)
        @conflicts << Conflict.build(:negative_property, prop, ":#{prop} の自己参照が矛盾します。", [proof, denial])
      end
      schema.disjoint_property_pairs.each do |a, b|
        next unless required[a] && required[b]

        message = "排他な :#{a} と :#{b} がともに自己参照を要求します。"
        @conflicts << Conflict.build(:negative_property, a, message, [required[a], required[b]])
      end
    end

    def add(id, prop, value, kind, premises = [])
      key = [id, prop, value].freeze
      return if @proofs.key?(key)

      proof = Evidence.new(kind, id, prop, value, premises)
      @proofs[key] = proof
      @queue << proof
    end

    def propagate(schema, identity)
      children = {}
      schema.properties.each_value do |spec|
        spec.super_properties.each { |parent| (children[parent] ||= []) << spec.name }
      end
      # 否定は上位から下位へ。推移関係や連鎖の否定から途中の辺の否定は導けない。
      @queue.each do |edge|
        id, prop, value = edge.subject, edge.predicate, edge.object
        identity.each_neighbor(id) { |other, same| add(other, prop, value, :negative_alias, [edge, same]) }
        spec = schema.property!(prop)
        next unless spec.object?

        identity.each_neighbor(value) { |other, same| add(id, prop, other, :negative_alias, [edge, same]) }
        children[prop]&.each { |child| add(id, child, value, :negative_sub_property, [edge]) }
        add(value, prop, id, :negative_symmetric, [edge]) if spec.symmetric
        inverse = schema.inverses[prop]
        add(value, inverse, id, :negative_inverse, [edge]) if inverse
      end
    end

    # 一端が同じで肯定と否定がある場合、もう一端は別個体でなければならない。
    def compare(schema, graph)
      incoming = {}
      @queue.each do |negative|
        id, prop, value = negative.subject, negative.predicate, negative.object
        (@data_edges[id] ||= []) << negative unless schema.property!(prop).object?
        edges = graph.fetch(prop)
        if (positive = edges.dig(id, value))
          message = ":#{id} の :#{prop} に #{value.inspect} が含まれることと否定が矛盾します。"
          @conflicts << Conflict.build(:negative_property, id, message, [positive, negative])
          next
        end
        if schema.property!(prop).object?
          edges[id]&.each { |other, edge| distinguish(value, other, edge, negative) }
        end
        index = incoming[prop] ||= reverse_index(edges)
        index[value]&.each { |edge| distinguish(id, edge.subject, edge, negative) }
      end
    end

    def reverse_index(edges)
      index = {}
      edges.each_value do |targets|
        targets.each { |value, edge| (index[value] ||= []) << edge }
      end
      index
    end

    def distinguish(a, b, positive, negative)
      key = [a, b].sort.freeze
      @differences[key] ||= Evidence.new(:property_difference, a, positive.predicate, b, [positive, negative])
    end
  end
end
