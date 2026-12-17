# frozen_string_literal: true

module Onto
  class Snapshot < Context
    include Query

    attr_reader :individuals

    Classification = Data.define(:status, :evidence)

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze, proofs: nil, relations: nil,
                   exclusions: {}.freeze, identity: Identity.new, count_differences: {}.freeze, expressions: {}.freeze,
                   restrictions: {}.freeze)
      types_map.each_value(&:freeze)
      super(schema, records.freeze, types_map.freeze, different_pairs.freeze, relations: relations, exclusions: exclusions,
            identity: identity.freeze, count_differences: count_differences, expressions: expressions, restrictions: restrictions)
      @proofs = proofs
      @individuals = records.transform_values { |rec| ProjectedIndividual.new(rec, self) }.freeze
      freeze
    end

    def [](id)
      @individuals.fetch(id)
    end

    def diff(after)
      Diff.new(self, after)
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
      Storage.save(path, @schema, @records, @different_pairs, asserted_identity_pairs)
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

    def explain_method(obj, method)
      id = obj.respond_to?(:id) ? obj.id : obj
      owners = ProjectedIndividual.method_owners(self[id], @schema)
      type = owners.fetch(method) { raise ArgumentError, ":#{id} に概念の公開メソッド #{method} がありません" }
      Evidence.new(:method, id, method, type, [evidence(id, type)]).to_text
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
