# frozen_string_literal: true

module Onto
  module Exporters
    module Shacl
      module_function

      def render(schema, targets, snapshot)
        lines = [
          "@prefix : <#{schema.prefix}> .",
          "@prefix sh: <http://www.w3.org/ns/shacl#> .",
          "@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .",
          "@prefix owl: <http://www.w3.org/2002/07/owl#> ."
        ]
        schema.properties.each_value do |spec|
          next unless spec.vocabulary

          terms = schema.vocabulary(spec.vocabulary).terms.values
          lines << ""
          lines << "[ a sh:NodeShape ; sh:targetSubjectsOf :#{spec.name} ; " \
                   "sh:property [ #{term_constraint(spec.name, terms)} ] ] ."
        end
        targets.each do |concept, rules|
          shape = ["a sh:NodeShape"]
          if snapshot
            snapshot.instances_of(concept).each { |item| shape << "sh:targetNode :#{item.id}" }
          else
            shape << "sh:targetClass :#{concept}"
          end
          rules.uniq.each do |rule|
            shape << (rule.kind == :required_if ? conditional(schema, rule) : "sh:property [ #{constraint(rule)} ]")
          end
          lines << ""
          lines << "[ #{shape.join(" ;\n  ")} ] ."
        end
        lines.join("\n")
      end

      def conditional(schema, rule)
        prop, value = rule.limit
        term = Turtle.property_value(schema, schema.property!(prop), value)
        "sh:or ( [ sh:not [ sh:property [ sh:path :#{prop} ; sh:hasValue #{term} ] ] ] " \
          "[ sh:property [ sh:path :#{rule.property} ; sh:minCount 1 ] ] )"
      end

      def constraint(rule)
        case rule.kind
        when :required then "sh:path :#{rule.property} ; sh:minCount 1"
        when :min_value, :max_value, :min_count, :max_count, :min_length, :max_length
          predicate = { min_value: :minInclusive, max_value: :maxInclusive, min_count: :minCount,
                        max_count: :maxCount, min_length: :minLength, max_length: :maxLength }.fetch(rule.kind)
          "sh:path :#{rule.property} ; sh:#{predicate} #{rule.limit}"
        when :pattern
          source = rule.limit.source.sub(/\A\\A/, "^").sub(/\\z\z/, "$")
          flags = rule.limit.casefold? ? ' ; sh:flags "i"' : ""
          "sh:path :#{rule.property} ; sh:pattern #{JSON.generate(source)}#{flags}"
        when :registered then "sh:path :#{rule.property} ; sh:class owl:NamedIndividual"
        when :closed then closure(rule.property)
        when :current_terms, :allowed_terms then term_constraint(rule.property, rule.terms)
        else raise ArgumentError, "SHACL 未対応の検証規則 :#{rule.kind}"
        end
      end

      def term_constraint(property, terms)
        iris = terms.map { |term| "<#{term.iri}>" }
        "sh:path :#{property} ; sh:in ( #{iris.join(' ')} )"
      end

      # Onto が個体の rdf:type に出力する閉鎖公理を検査する。
      def closure(property)
        <<~SHAPE.chomp
          sh:path rdf:type ;
              sh:qualifiedMinCount 1 ;
              sh:qualifiedValueShape [
                sh:class owl:Restriction ;
                sh:property [ sh:path owl:onProperty ; sh:hasValue :#{property} ] ;
                sh:property [
                  sh:path owl:allValuesFrom ;
                  sh:minCount 1 ;
                  sh:or (
                    [ sh:in ( owl:Nothing ) ]
                    [ sh:property [ sh:path owl:oneOf ; sh:minCount 1 ] ]
                  )
                ]
              ]
        SHAPE
      end
    end
  end
end
