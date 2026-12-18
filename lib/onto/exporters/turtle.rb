# frozen_string_literal: true

require "json"

module Onto
  module Exporters
    module Turtle
      SKOS_PROPERTIES = { pref_label: "prefLabel", alt_label: "altLabel", definition: "definition" }.freeze
      SKOS_LINKS = { broader: "broader", narrower: "narrower", related: "related",
                     exact_match: "exactMatch", close_match: "closeMatch" }.freeze

      module_function

      def schema(schema)
        lines = [
          "@prefix : <#{schema.prefix}> .",
          "@prefix owl: <http://www.w3.org/2002/07/owl#> .",
          "@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .",
          "@prefix xsd: <http://www.w3.org/2001/XMLSchema#> ."
        ]
        if !schema.vocabularies.empty? || schema.concepts.each_value.any? { |meta| !meta.annotations.empty? }
          lines << "@prefix skos: <http://www.w3.org/2004/02/skos/core#> ."
        end
        if schema.title || schema.vocabularies.values.any? { |v| v.title || v.terms.values.any?(&:replaced_by) }
          lines << "@prefix dcterms: <http://purl.org/dc/terms/> ."
        end
        lines << ""
        lines << ": a owl:Ontology ." if schema.title || schema.version
        lines << ": dcterms:title #{JSON.generate(schema.title)} ." if schema.title
        lines << ": owl:versionInfo #{JSON.generate(schema.version)} ." if schema.version
        lines.concat(schema.properties.values.map(&:to_turtle))
        schema.properties.each_value do |spec|
          lines << ":#{spec.name} rdfs:domain :#{spec.domain} ." if spec.domain
          lines << ":#{spec.name} rdfs:range :#{spec.range} ." if spec.range
          lines << ":#{spec.name} a owl:TransitiveProperty ." if spec.transitive
          lines << ":#{spec.name} a owl:SymmetricProperty ." if spec.symmetric
          lines << ":#{spec.name} a owl:ReflexiveProperty ." if spec.reflexive
          lines << ":#{spec.name} a owl:IrreflexiveProperty ." if spec.irreflexive
          lines << ":#{spec.name} a owl:AsymmetricProperty ." if spec.asymmetric
          lines << ":#{spec.name} a owl:FunctionalProperty ." if spec.functional
          lines << ":#{spec.name} a owl:InverseFunctionalProperty ." if spec.inverse_functional
          spec.super_properties.each { |parent| lines << ":#{spec.name} rdfs:subPropertyOf :#{parent} ." }
          next unless spec.inverse_of
          next if spec.name > spec.inverse_of && schema.property!(spec.inverse_of).inverse_of

          lines << ":#{spec.name} owl:inverseOf :#{spec.inverse_of} ."
        end
        schema.disjoint_property_pairs.sort.each { |a, b| lines << ":#{a} owl:propertyDisjointWith :#{b} ." }
        schema.property_chains.each do |path, result|
          names = path.map { |name| ":#{name}" }.join(" ")
          lines << ":#{result} owl:propertyChainAxiom ( #{names} ) ."
        end
        schema.concepts.each_value do |meta|
          lines.concat(meta.to_turtle)
          lines.concat(annotations(":#{meta.name}", meta))
        end
        schema.vocabularies.each_value { |vocab| lines.concat(vocabulary(schema, vocab)) }
        schema.disjoint_pairs.each { |a, b| lines << ":#{a} owl:disjointWith :#{b} ." }
        lines.join("\n")
      end

      def annotations(subject, meta)
        meta.annotations.map do |entry|
          literal = JSON.generate(entry.text)
          literal << "@#{entry.lang}" if entry.lang
          "#{subject} skos:#{SKOS_PROPERTIES.fetch(entry.kind)} #{literal} ."
        end
      end

      def vocabulary(schema, vocab)
        lines = ["<#{vocab.iri}> a skos:ConceptScheme ."]
        lines << "<#{vocab.iri}> dcterms:title #{JSON.generate(vocab.title)} ." if vocab.title
        vocab.terms.each_value do |term|
          subject = "<#{term.iri}>"
          lines << "#{subject} a skos:Concept ."
          lines << "#{subject} skos:inScheme <#{vocab.iri}> ."
          lines << "#{subject} skos:notation #{JSON.generate(term.code)} ." if term.code
          lines << "#{subject} owl:deprecated true ." if term.deprecated?
          lines << "#{subject} dcterms:isReplacedBy <#{term.replaced_by.iri}> ." if term.replaced_by
          lines.concat(annotations(subject, term))
          term.links.each do |kind, scheme, name|
            other = schema.vocabulary(scheme)[name]
            lines << "#{subject} skos:#{SKOS_LINKS.fetch(kind)} <#{other.iri}> ."
          end
        end
        lines
      end

      def property_value(schema, spec, value)
        if spec.vocabulary
          "<#{schema.vocabulary(spec.vocabulary)[value].iri}>"
        elsif spec.object?
          ":#{value}"
        else
          JSON.generate(value)
        end
      end

      def individuals(snapshot)
        facts(snapshot.schema, snapshot.records, snapshot.different_pairs, snapshot.asserted_identity_pairs)
      end

      def facts_document(schema, body)
        ["@prefix : <#{schema.prefix}> .", "@prefix owl: <http://www.w3.org/2002/07/owl#> .",
         "", body].join("\n")
      end

      def facts(schema, records, different_pairs, identities)
        lines = []
        records.each do |id, rec|
          lines << ":#{id} a owl:NamedIndividual ."
          rec.asserted_types.each { |t| lines << ":#{id} a :#{t} ." }
          rec.negative_types.each { |t| lines << ":#{id} a [ a owl:Class ; owl:complementOf :#{t} ] ." }
          rec.props.each do |prop, raw|
            spec = schema.properties.fetch(prop)
            Array(raw).each do |v|
              value = property_value(schema, spec, v)
              lines << ":#{id} :#{prop} #{value} ."
            end
          end
          rec.negative_assertions.each do |prop, raw|
            spec = schema.property!(prop)
            target = spec.object? || spec.vocabulary ? "targetIndividual" : "targetValue"
            value = property_value(schema, spec, raw)
            lines << "[] a owl:NegativePropertyAssertion ; owl:sourceIndividual :#{id} ; " \
                     "owl:assertionProperty :#{prop} ; owl:#{target} #{value} ."
          end
          rec.closed_properties.each do |prop|
            schema.object_property!(prop)
            ids = Array(rec.props[prop]).map { |v| ":#{v}" }
            filler = ids.empty? ? "owl:Nothing" : "[ a owl:Class ; owl:oneOf ( #{ids.join(' ')} ) ]"
            lines << ":#{id} a [ a owl:Restriction ; owl:onProperty :#{prop} ; " \
                     "owl:allValuesFrom #{filler} ] ."
          end
        end
        different_pairs.sort.each do |left, right|
          lines << ":#{left} owl:differentFrom :#{right} ."
        end
        identities.sort.each do |left, right|
          lines << ":#{left} owl:sameAs :#{right} ."
        end
        lines.join("\n")
      end
    end
  end
end
