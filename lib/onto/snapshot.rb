# frozen_string_literal: true

module Onto
  class Snapshot < Context
    include Query

    attr_reader :individuals, :sources
    attr_reader :inference_state

    def incremental? = !@recomputed.nil?
    def recomputed_ids = @recomputed || @records.keys.freeze

    Classification = Data.define(:status, :evidence)

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze, proofs: nil, relations: nil,
                   exclusions: {}.freeze, identity: Identity.new, count_differences: {}.freeze, expressions: {}.freeze,
                   restrictions: {}.freeze, sources: {}.freeze, state: nil, recomputed: nil)
      @inference_state, @recomputed = state, recomputed
      @sources = sources.freeze
      types_map.each_value(&:freeze)
      super(schema, records.freeze, types_map.freeze, different_pairs.freeze, relations: relations, exclusions: exclusions,
            identity: identity.freeze, count_differences: count_differences, expressions: expressions, restrictions: restrictions)
      @proofs = proofs
      orders = {}
      @individuals = records.transform_values { |rec| ProjectedIndividual.new(rec, self, orders) }.freeze
      freeze
    end

    def [](id)
      @individuals.fetch(id)
    end

    def diff(after)
      Diff.new(self, after)
    end

    def to_world
      World.new(@schema, source: self)
    end

    def what_if(&edit)
      raise ArgumentError, "what_if に編集ブロックが必要です" unless edit

      Preview.new(self) { to_world.tap(&edit) }
    end

    def facts_from(source)
      @sources.fetch(source)
      @records.flat_map do |id, record|
        record.fact_sources.filter_map do |(kind, field, value), ids|
          Repairs::Edit.new(kind, id, field, value) if ids.include?(source)
        end
      end.freeze
    end

    def without_source(source)
      what_if { |w| w.retract_source!(source) }
    end

    # 根拠だけが変わる場合も含め、撤回前後で差のある個体を返す。
    def depends_on(source)
      diff(to_world.retract_source!(source).reason).changed_ids
    end

    def essential_sources(obj, name)
      id = obj.respond_to?(:id) ? obj.id : obj
      status = classify(id, name)
      return [].freeze if status == :unknown

      @sources.keys.select do |source|
        to_world.retract_source!(source).reason.classify(id, name) != status
      end.sort.freeze
    end

    def asserted_identity_pairs
      @identity.asserted_pairs
    end

    def identity_pairs
      pairs = Set.new
      @identity.each_group do |members|
        members.sort.combination(2) { |pair| pairs.add(pair.freeze) }
      end
      pairs.freeze
    end

    def save(path)
      Storage.save(path, @schema, @records, @different_pairs, asserted_identity_pairs, @sources)
    end

    def resolve(value)
      value.is_a?(Symbol) ? @individuals.fetch(value, value) : value
    end

    # 未導出というだけでは非所属ではない。排他関係または反例の証明が必要。
    def classify(obj, name)
      id = obj.respond_to?(:id) ? obj.id : obj
      @schema.concepts.fetch(name)
      return :entailed if instance_of?(id, name)

      disjoint_from?(id, name) ? :refuted : :unknown
    end

    # 差分では未確定の概念を列挙せず、所属と非所属の証拠から比較対象を集める。
    def known_classifications(id)
      types = @types_map.fetch(id)
      excluded = @exclusions[id]&.keys || []
      @schema.each_disjoint_pair_for(types) do |a, b|
        excluded << b if types.include?(a)
        excluded << a if types.include?(b)
      end
      states = {}
      excluded.uniq.each do |name|
        states[name] = :refuted
        @schema.descendants_of(name).each { |child| states[child] = :refuted }
      end
      types.each { |type| states[type] = :entailed }
      states.freeze
    end

    def classify_value(id, prop, value)
      rule = value_rule(prop, value)
      return :entailed if rule.satisfied?(self, id)

      rule.refutation(self, id) ? :refuted : :unknown
    end

    def negative_evidence(id, prop, value)
      @records.fetch(id)
      value_rule(prop, value).refutation(self, id)
    end

    def classification(obj, name)
      Classification.new(classify(obj, name), evidence(obj, name))
    end

    def proofs(obj, name, limit: 8, max_trials: 64)
      id = obj.respond_to?(:id) ? obj.id : obj
      ProofSet.new(self, id, name, limit: limit, max_trials: max_trials)
    end

    def evidence(obj, name)
      id = obj.respond_to?(:id) ? obj.id : obj
      meta = @schema.concepts.fetch(name)
      kind = membership(id, meta)
      return @proofs.fetch(id).fetch(name) if kind && @proofs
      return Evidence.new(kind, id, :type, name) if kind

      exclusion = exclusion_evidence(id, name)
      return Evidence.new(:refuted, id, :not_a, name, [exclusion]) if exclusion

      reasons = meta.explain_failure(self, id).map do |message|
        Evidence.new(:reason, id, :reason, message.freeze)
      end
      Evidence.new(:unproven, id, :type, name, reasons)
    end

    def explain(obj, name)
      evidence(obj, name).to_text
    end

    def method_providers(obj, method)
      id = obj.respond_to?(:id) ? obj.id : obj
      MethodResolution.new(self[id], @schema).providers.fetch(method) { [].freeze }
    end

    def method_conflicts(obj = nil)
      unless obj.nil?
        id = obj.respond_to?(:id) ? obj.id : obj
        return MethodResolution.new(self[id], @schema).conflicts
      end

      @individuals.each_key.each_with_object({}) do |id, found|
        conflicts = method_conflicts(id)
        found[id] = conflicts unless conflicts.empty?
      end.freeze
    end

    def check_method_conflicts!
      found = method_conflicts
      raise MethodConflictError.new(found) unless found.empty?

      self
    end

    def method_evidence(obj, method)
      id = obj.respond_to?(:id) ? obj.id : obj
      resolution = MethodResolution.new(self[id], @schema)
      type = resolution.owners.fetch(method) { raise ArgumentError, ":#{id} に概念の公開メソッド #{method} がありません" }
      facts = [evidence(id, type)]
      if (types = resolution.conflicts[method])
        others = (types - [type]).map { |other| evidence(id, other) }
        facts << Evidence.new(:method_conflict, id, method, types, others)
      end
      Evidence.new(:method, id, method, type, facts)
    end

    def explain_method(obj, method)
      method_evidence(obj, method).to_text
    end

    def explain_not(obj, name)
      proof = evidence(obj, name)
      return proof.to_text if proof.kind == :refuted
      return proof.label unless proof.kind == :unproven

      lines = proof.premises.each_with_index.map { |reason, i| "#{i + 1}. #{reason.to_text}" }
      (["[#{proof.subject} が :#{name} と推論されない理由]"] + lines).join("\n")
    end

    def to_mermaid(obj, name)
      id = obj.respond_to?(:id) ? obj.id : obj
      meta = @schema.concepts.fetch(name)
      Exporters::Mermaid.render(self, id, meta, membership(id, meta))
    end

    # 明示した事実と閉鎖だけを出力する。推論結果は書き戻さない。
    def closure_to_turtle
      Exporters::Turtle.individuals(self)
    end

    def facts_to_turtle
      ["@prefix : <#{@schema.prefix}> .", "@prefix owl: <http://www.w3.org/2002/07/owl#> .",
       "", closure_to_turtle].join("\n")
    end

    def to_turtle
      [@schema.to_turtle, closure_to_turtle].join("\n\n")
    end

    # 検索用のグラフを毎回作る。呼び出し側が変更しても Snapshot には反映しない。
    def to_rdf_graph(inferred: false)
      require "rdf/turtle"
      graph = RDF::Graph.new << RDF::Turtle::Reader.new(to_turtle, validate: true)
      if inferred
        @identity.each_group do |members|
          members.permutation(2) do |left, right|
            graph << [RDF::URI("#{@schema.prefix}#{left}"), RDF::OWL.sameAs, RDF::URI("#{@schema.prefix}#{right}")]
          end
        end
        @individuals.each do |id, item|
          subject = RDF::URI("#{@schema.prefix}#{id}")
          item.inferred_types.each do |type|
            graph << [subject, RDF.type, RDF::URI("#{@schema.prefix}#{type}")]
          end
          inferred_properties(id).each do |prop, values|
            predicate = RDF::URI("#{@schema.prefix}#{prop}")
            spec = @schema.property!(prop)
            values.each do |value|
              object = if spec.object?
                         RDF::URI("#{@schema.prefix}#{value}")
                       elsif spec.vocabulary
                         RDF::URI(@schema.vocabulary(spec.vocabulary)[value].iri)
                       else
                         RDF::Literal(value)
                       end
              graph << [subject, predicate, object]
            end
          end
        end
      end
      graph
    end

    def sparql(text, inferred: true)
      require_relative "sparql"
      Sparql.query(self, text, inferred: inferred)
    end

    private

    def value_rule(prop, value)
      rule = Axioms::HasValue.new(prop, value)
      rule.validate!(@schema)
      rule
    end

    def membership(id, meta)
      return unless instance_of?(id, meta.name)
      return @proofs.fetch(id).fetch(meta.name).kind if @proofs
      return :asserted if @records.fetch(id).asserted_types.include?(meta.name)
      return :inferred if meta.satisfied?(self, id)

      :inherited
    end
  end
end
