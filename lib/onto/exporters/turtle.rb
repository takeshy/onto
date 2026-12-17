# frozen_string_literal: true

require "json"

module Onto
  module Exporters
    module Turtle
      SKOS_PROPERTIES = { pref_label: "prefLabel", alt_label: "altLabel", definition: "definition" }.freeze

      module_function

      def schema(schema)
        lines = [
          "@prefix : <#{schema.prefix}> .",
          "@prefix owl: <http://www.w3.org/2002/07/owl#> .",
          "@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .",
          "@prefix xsd: <http://www.w3.org/2001/XMLSchema#> ."
        ]
        if schema.concepts.each_value.any? { |meta| !meta.annotations.empty? }
          lines << "@prefix skos: <http://www.w3.org/2004/02/skos/core#> ."
        end
        lines << "@prefix dcterms: <http://purl.org/dc/terms/> ." if schema.title
        lines << ""
        lines << ": a owl:Ontology ." if schema.title || schema.version
        lines << ": dcterms:title #{JSON.generate(schema.title)} ." if schema.title
        lines << ": owl:versionInfo #{JSON.generate(schema.version)} ." if schema.version
        lines.concat(schema.properties.values.map(&:to_turtle))
        schema.properties.each_value do |spec|
          lines << ":#{spec.name} rdfs:domain :#{spec.domain} ." if spec.domain
          lines << ":#{spec.name} rdfs:range :#{spec.range} ." if spec.range
          lines << ":#{spec.name} a owl:TransitiveProperty ." if spec.transitive
          next unless spec.inverse_of
          next if spec.name > spec.inverse_of && schema.property!(spec.inverse_of).inverse_of

          lines << ":#{spec.name} owl:inverseOf :#{spec.inverse_of} ."
        end
        schema.concepts.each_value do |meta|
          lines.concat(meta.to_turtle)
          meta.annotations.each do |entry|
            literal = JSON.generate(entry.text)
            literal << "@#{entry.lang}" if entry.lang
            lines << ":#{meta.name} skos:#{SKOS_PROPERTIES.fetch(entry.kind)} #{literal} ."
          end
        end
        schema.disjoint_pairs.each { |a, b| lines << ":#{a} owl:disjointWith :#{b} ." }
        lines.join("\n")
      end

      def individuals(snapshot)
        lines = []
        snapshot.records.each do |id, rec|
          lines << ":#{id} a owl:NamedIndividual ."
          rec.asserted_types.each { |t| lines << ":#{id} a :#{t} ." }
          rec.props.each do |prop, raw|
            spec = snapshot.schema.properties.fetch(prop)
            Array(raw).each do |v|
              value = spec.object? ? ":#{v}" : JSON.generate(v)
              lines << ":#{id} :#{prop} #{value} ."
            end
          end
          rec.closed_properties.each do |prop|
            snapshot.schema.object_property!(prop)
            ids = Array(rec.props[prop]).map { |v| ":#{v}" }
            filler = ids.empty? ? "owl:Nothing" : "[ a owl:Class ; owl:oneOf ( #{ids.join(' ')} ) ]"
            lines << ":#{id} a [ a owl:Restriction ; owl:onProperty :#{prop} ; " \
                     "owl:allValuesFrom #{filler} ] ."
          end
        end
        snapshot.different_pairs.sort.each do |left, right|
          lines << ":#{left} owl:differentFrom :#{right} ."
        end
        lines.join("\n")
      end
    end
  end
end
