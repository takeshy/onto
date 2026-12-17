# frozen_string_literal: true

module Onto
  # 一回の展開だけで使う有向グラフ。辺ごとに最初に得られた証明を保存する。
  class RelationClosure
    EMPTY = {}.freeze
    private_constant :EMPTY

    def initialize(schema, identity)
      @schema = schema
      @identity = identity
      @graph = {}
      @incoming = {}
      @chains = {}
      @pending = []
      @transitive = Set.new
      @self_properties = []
      schema.disjoint_property_pairs.each { |pair| pair.each { |name| @graph[name] ||= {} } }
      schema.properties.each_value do |spec|
        @self_properties << spec if spec.reflexive || spec.irreflexive || spec.asymmetric
        @incoming[spec.name] = {} if spec.inverse_functional
        if !identity.empty? || spec.functional || spec.inverse_functional || spec.transitive ||
           spec.symmetric || spec.reflexive || spec.irreflexive || spec.asymmetric || schema.inverses.key?(spec.name)
          @graph[spec.name] = {}
        end
        spec.super_properties.each do |parent|
          @graph[spec.name] ||= {}
          @graph[parent] ||= {}
        end
      end
      schema.property_chains.each do |path, result|
        @graph[result] ||= {}
        path.each_with_index do |prop, i|
          @graph[prop] ||= {}
          @incoming[prop] ||= {}
          (@chains[prop] ||= []) << [path.take(i).reverse, path.drop(i + 1), result]
        end
      end
    end

    def expand(records, required, denied = [])
      denied.each { |_, prop, _, _| @graph[prop] ||= {} }
      records.each_value do |record|
        record.negative_assertions.each { |prop, _| @graph[prop] ||= {} }
      end
      required.each { |proof| @graph[proof.predicate] ||= {} }
      return @graph if @graph.empty?

      # 推論より明示を優先するため、初期の辺をすべて登録してから処理する。
      records.each do |id, record|
        record.props.each do |prop, raw|
          next unless @graph.key?(prop)

          Array(raw).each { |value| add(id, prop, value, :value, record.source_evidence(:value, prop, value)) }
        end
      end
      required.each do |proof|
        add(proof.subject, proof.predicate, proof.object, proof.kind, proof.premises)
      end
      unless @self_properties.empty?
        @individual_ids = individual_ids(records, required)
        @self_properties.each do |spec|
          next unless spec.reflexive

          @individual_ids.each { |id| add(id, spec.name, id, :reflexive) }
        end
      end

      until @pending.empty?
        # each は走査中に末尾へ追加した辺も処理する。
        @pending.each { |edge| apply_rules(edge) }
        @pending.clear
        @transitive.each { |prop| expand_paths(prop) }
        @transitive.clear
      end
      @graph
    end

    def negatives(records, denied = [])
      NegativeRelations.new(@schema, @identity, records, @graph, @individual_ids, denied)
    end

    def inverse_functional_sources
      @incoming.select { |prop, _| @schema.property!(prop).inverse_functional }.each_value do |targets|
        targets.each_value(&:freeze)
        targets.freeze
      end.freeze
    end

    private

    # 未登録の参照先も名前付き個体。自己辺を扱っても Record は増やさない。
    def individual_ids(records, required)
      ids = records.keys.to_set
      records.each_value do |record|
        record.props.each { |prop, raw| ids.merge(Array(raw)) if @schema.property!(prop).object? }
        record.negative_assertions.each { |prop, value| ids << value if @schema.property!(prop).object? }
      end
      required.each { |edge| ids << edge.object if @schema.property!(edge.predicate).object? }
      @identity.each_group { |members| ids.merge(members) }
      ids
    end

    def add(source, prop, target, kind, premises = [])
      edges = (@graph.fetch(prop)[source] ||= {})
      return if edges.key?(target)

      proof = Evidence.new(kind, source, prop, target, premises)
      edges[target] = proof
      if (index = @incoming[prop])
        (index[target] ||= {})[source] = proof
      end
      @transitive << prop if kind != :transitive && @schema.property!(prop).transitive
      @pending << proof
    end

    def apply_rules(edge)
      source, prop, target = edge.subject, edge.predicate, edge.object
      spec = @schema.property!(prop)
      @identity.each_neighbor(source) { |other, same| add(other, prop, target, :same_value, [edge, same]) }
      if spec.object?
        @identity.each_neighbor(target) { |other, same| add(source, prop, other, :same_value, [edge, same]) }
      end
      spec.super_properties.each { |parent| add(source, parent, target, :sub_property, [edge]) }
      add(target, prop, source, :symmetric, [edge]) if spec.symmetric
      inverse = @schema.inverses[prop]
      add(target, inverse, source, :inverse, [edge]) if inverse

      # 連鎖の途中の辺が最後に判明した場合も、その位置から両方向にたどる。
      @chains[prop]&.each do |left, right, result|
        starts = paths(@incoming, source, left)
        next if starts.empty?

        ends = paths(@graph, target, right)
        starts.each do |from, prefix|
          ends.each do |to, suffix|
            add(from, result, to, :property_chain, [*prefix.reverse, edge, *suffix])
          end
        end
      end
    end

    # 同じ段階で同じ個体に着いた経路は、以後の候補が等しいため一つにまとめる。
    def paths(index, start, steps)
      frontier = { start => [] }
      steps.each do |step|
        following = {}
        frontier.each do |id, path|
          index.fetch(step).fetch(id, EMPTY).each do |other, edge|
            following[other] ||= [*path, edge]
          end
        end
        frontier = following
        break if frontier.empty?
      end
      frontier
    end

    # 推移性は始点ごとの幅優先探索でまとめて処理し、新しい辺を他の規則にも渡す。
    def expand_paths(prop)
      edges = @graph.fetch(prop)
      direct = edges.transform_values(&:dup)
      edges.each do |source, reached|
        queue = reached.keys
        queue.each do |middle|
          direct.fetch(middle, EMPTY).each do |target, edge|
            next if reached.key?(target)

            add(source, prop, target, :transitive, [reached.fetch(middle), edge])
            queue << target
          end
        end
      end
    end
  end
end
