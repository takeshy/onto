# frozen_string_literal: true

require "json"

module Onto
  module Exporters
    module Turtle
      module_function

      def schema(schema)
        lines = [
          "@prefix : <#{schema.prefix}> .",
          "@prefix owl: <http://www.w3.org/2002/07/owl#> .",
          "@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .",
          "@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .",
          ""
        ]
        lines.concat(schema.properties.values.map(&:to_turtle))
        schema.concepts.each_value { |meta| lines.concat(meta.to_turtle) }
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
