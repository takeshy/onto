# frozen_string_literal: true

module Onto
  # 未変更の証明を共有しても、Ruby の個体と参照先は必ず新しい投影に作り直す。
  InferenceState = Data.define(:types, :proofs, :exclusions, :expressions, :restrictions,
                              :differences, :identity, :relations, :required) do
    def project(schema, records, different, sources, recomputed: nil)
      Snapshot.new(schema, records, types, different, proofs: proofs, sources: sources,
                   relations: relations, exclusions: exclusions, identity: identity,
                   count_differences: differences, expressions: expressions, restrictions: restrictions,
                   state: self, recomputed: recomputed)
    end
  end

  class Incremental
    LOCAL_RULES = [Axioms::SomeValuesFrom, Axioms::AllValuesFrom, Axioms::AllValuesFromNot,
                   Axioms::MinCardinality, Axioms::MaxCardinality, Axioms::ExactCardinality,
                   Axioms::HasValue, Axioms::DataValuesFrom, Axioms::IntersectionOf,
                   Axioms::UnionOf, Axioms::ComplementOf].freeze

    def initialize(previous, schema, records, different, identities, sources)
      unless previous.is_a?(Snapshot) && previous.schema.equal?(schema)
        raise ArgumentError, "previous には同じスキーマの Snapshot が必要です"
      end

      @previous, @old = previous, previous.inference_state
      @schema, @records, @different, @identities, @sources = schema, records, different, identities, sources
    end

    # 安全に分離できないときは nil を返し、通常の全件推論を使う。
    def run
      return unless @old && @old.identity.empty? && @identities.empty? && @previous.asserted_identity_pairs.empty?
      return unless @previous.sources == @sources && local_rules?

      affected = affected_ids
      return if @records.keys.all? { |id| affected.include?(id) }

      subset = @records.select { |id, _| affected.include?(id) }.freeze
      if affected.empty?
        return @old.project(@schema, @records, @different, @sources, recomputed: [].freeze)
      end

      pairs = @different.select { |a, b| affected.include?(a) || affected.include?(b) }.to_set.freeze
      fresh = Reasoner.new(@schema, subset, pairs, sources: @sources).infer
      return unless fresh.identity.empty?

      state = merge(fresh, affected)
      state.project(@schema, @records, @different, @sources, recomputed: subset.keys.freeze)
    end

    private

    # 固定の参照先、キー、拡張公理は明示した辺を越えて別の連結成分に影響し得る。
    def local_rules?
      return false if @schema.definition_index.mixed?

      @schema.concepts.each_value.all? do |meta|
        meta.keys.empty? && meta.requirements.all? do |rule|
          LOCAL_RULES.include?(rule.class) && !(rule.is_a?(Axioms::HasValue) && rule.reference)
        end
      end
    end

    def same_facts?(a, b)
      a && b && a.props == b.props && a.asserted_types.to_a == b.asserted_types.to_a &&
        a.closed_properties == b.closed_properties && a.negative_types == b.negative_types &&
        a.negative_assertions == b.negative_assertions && a.fact_sources == b.fact_sources
    end

    # 削除された辺の元の参照先と追加された辺の新しい参照先を両方含める。
    def affected_ids
      old = @previous.records
      changed = (@records.keys | old.keys).reject { |id| same_facts?(old[id], @records[id]) }.to_set
      (@different ^ @previous.different_pairs).each { |pair| changed.merge(pair) }
      return changed if changed.empty?

      graph = Hash.new { |h, k| h[k] = [] }
      connect = lambda do |a, b|
        graph[a] << b
        graph[b] << a
      end
      (@different | @previous.different_pairs).each { |a, b| connect.call(a, b) }
      [old, @records].each do |records|
        records.each do |id, record|
          record.props.each do |prop, raw|
            next unless @schema.property!(prop).object?

            Array(raw).each { |value| connect.call(id, value) }
          end
          record.negative_assertions.each do |prop, value|
            connect.call(id, value) if @schema.property!(prop).object?
          end
        end
      end
      queue = changed.to_a
      queue.each { |id| graph[id].each { |target| queue << target if changed.add?(target) } }
      changed
    end

    def merge(fresh, affected)
      maps = %i[types proofs exclusions expressions restrictions].map do |field|
        previous = @old.public_send(field)
        current = fresh.public_send(field)
        combined = {}
        @records.each_key do |id|
          entry = (affected.include?(id) ? current : previous)[id]
          combined[id] = entry if entry
        end
        combined.freeze
      end
      differences = @old.differences.reject { |(a, b), _| affected.include?(a) || affected.include?(b) }
      required = @old.required.reject { |proof| affected.include?(proof.subject) } + fresh.required
      # データ値に対する肯定・否定の組から別成分間の相異性も得られるため、関係は全体で再構築。
      relations = Relations.new(@schema, @records, required: required)
      InferenceState.new(*maps, differences.merge(fresh.differences).freeze, fresh.identity, relations, required.freeze)
    end
  end
end
