# frozen_string_literal: true

module W3C
  # 選択したケースの前提だけを DSL に変換する。未知の述語は無視しない。
  class WorldBuilder
    def self.concept_name(name)
      :"Class_#{name}"
    end

    def initialize
      @classes = Hash.new { |h, name| h[name] = [] }
      @properties = Hash.new { |h, name| h[name] = {} }
      @types = Hash.new { |h, name| h[name] = [] }
      @edges = Hash.new { |h, pair| h[pair] = [] }
      @different = []
      @same = []
      @negative = []
      @chains = []
    end

    def build(premise)
      premise.each { |row| register(*row) }
      # Keys-001/002 の owl:Thing は前提の全名前付き個体を含む。
      @types.each_value { |types| types << :AllIndividuals } if @classes.key?(:AllIndividuals)
      world = schema.new_world
      @types.each { |id, types| world.individual(id, type: types) }
      @edges.each { |(id, property), values| world[id].public_send("#{property}=", values) }
      @different.each { |a, b| world.assert_different!(a, b) }
      @same.each { |a, b| world.assert_same!(a, b) }
      @negative.each { |triple| world.assert_not!(*triple) }
      world
    end

    private

    def declare(term)
      name = WorldBuilder.concept_name(term)
      @classes[name]
      name
    end

    def register(subject, predicate, object, filler = nil, kind = nil, qualifier = nil)
      if predicate == "owl:hasKey"
        owner = subject == "owl:Thing" ? :AllIndividuals : declare(subject)
        @classes[owner] << [predicate, object.map(&:to_sym)]
        return
      end

      if predicate == "somePath"
        path = object.map(&:to_sym)
        path.each { |prop| @properties[prop] }
        @classes[declare(subject)] << [predicate, path, declare(filler)]
        return
      end

      if subject == "owl:Thing" && predicate == "owl:maxCardinality" && filler == 1 && kind == "required"
        @properties[object.to_sym][:functional] = true
        return
      end

      if %w[owl:unionOf owl:intersectionOf].include?(predicate)
        @classes[declare(subject)] << [predicate, object.map { |member| declare(member) }]
        return
      end

      if predicate == "owl:propertyChainAxiom"
        path = object.map(&:to_sym)
        (path + [subject.to_sym]).each { |prop| @properties[prop] }
        @chains << [path, subject.to_sym]
        return
      end

      s, o = subject.to_sym, object.to_sym
      case predicate
      when "rdf:type"
        case object
        when "owl:TransitiveProperty" then @properties[s][:transitive] = true
        when "owl:SymmetricProperty" then @properties[s][:symmetric] = true
        when "owl:AsymmetricProperty" then @properties[s][:asymmetric] = true
        when "owl:ReflexiveProperty" then @properties[s][:reflexive] = true
        when "owl:IrreflexiveProperty" then @properties[s][:irreflexive] = true
        when "owl:NamedIndividual" then @types[s]
        when "owl:FunctionalProperty" then @properties[s][:functional] = true
        when "owl:InverseFunctionalProperty" then @properties[s][:inverse_functional] = true
        when /:/ then raise "Unsupported rdf:type #{object}"
        else @types[s] << declare(o)
        end
      when "owl:propertyDisjointWith"
        (@properties[s][:disjoint_with] ||= []) << o
        @properties[o]
      when "negativeObject", "negativeData"
        @types[s]
        if predicate == "negativeObject"
          filler = filler.to_sym
          @types[filler]
          @properties[o]
        else
          @properties[o][:type] = filler.is_a?(Integer) ? :integer : :string
        end
        @negative << [s, o, filler]
      when "stringValue", "integerValue"
        @types[s]
        @properties[o][:type] = predicate == "stringValue" ? :string : :integer
        @edges[[s, object]] << filler
      when "notType"
        negative = declare("Complement_#{o}")
        @classes[negative] << ["owl:complementOf", declare(o)]
        @types[s] << negative
      when "owl:disjointWith", "rdfs:subClassOf", "owl:complementOf"
        @classes[declare(s)] << [predicate, declare(o)]
      when "owl:differentFrom"
        @types[s]
        @types[o]
        @different << [s, o]
      when "owl:sameAs"
        @same << [s, o]
      when "owl:inverseOf"
        @properties[s][:inverse_of] = o
        @properties[o]
      when "owl:equivalentProperty"
        (@properties[s][:sub_property_of] ||= []) << o
        (@properties[o][:sub_property_of] ||= []) << s
      when "rdfs:subPropertyOf"
        (@properties[s][:sub_property_of] ||= []) << o
        @properties[o]
      when "rdfs:domain", "rdfs:range"
        @properties[s][predicate.delete_prefix("rdfs:").to_sym] = declare(o)
      when "subClassOfAll"
        @properties[o]
        @classes[declare(s)] << [predicate, o, declare(filler)]
      when "dataSomeValuesFrom", "dataAllValuesFrom"
        @properties[o][:type] = :integer
        @classes[declare(s)] << [predicate, o, filler.transform_keys(&:to_sym)]
      when "owl:onProperty"
        @properties[o]
        @classes[declare(s)] << [predicate, o]
      when "owl:someValuesFrom", "owl:allValuesFrom"
        @classes[declare(s)] << [predicate, declare(o)]
      when "owl:hasValue"
        @types[o]
        @classes[declare(s)] << [predicate, o]
      when "owl:maxCardinality", "owl:minCardinality", "owl:cardinality", "owl:maxQualifiedCardinality"
        @properties[o]
        owner = kind == "member" ? declare("Restriction_#{s}") : declare(s)
        @types[s] << owner if kind == "member"
        @classes[owner] << [predicate, o, filler, kind, qualifier && declare(qualifier)]
      when "p", "q", "p1", "p2", "hasMother", "hasSister", "prop", "fatherOf", "f", "ifp",
           "hasFather", "hasChild", "parentOf", "marriedTo", "hasSon", "path", "hasLeader"
        @types[s]
        @types[o]
        @properties[predicate.to_sym]
        @edges[[s, predicate]] << o
      else
        raise "Unsupported premise predicate #{predicate}"
      end
    end

    def schema
      classes, properties, chains = @classes, @properties, @chains
      Onto.define(prefix: "urn:onto:w3c:") do
        chains.each { |path, result| property_chain path, implies: result }
        # property の定義場所だけを用意する。個体の型や domain は追加しない。
        concept :Properties do
          properties.each { |prop, options| property prop, multiple: true, **options }
        end
        classes.each do |name, rules|
          concept name do
            on_property = rules.assoc("owl:onProperty")&.last
            rules.each do |predicate, other, filler, kind, qualifier|
              case predicate
              when "owl:hasKey" then has_key(*other)
              when "somePath"
                equivalent_to other.reverse_each.reduce(filler) { |target, prop| some_values_from(prop, is_a: target) }
              when "owl:unionOf" then equivalent_to union_of(*other)
              when "owl:intersectionOf" then equivalent_to intersection_of(*other)
              when "owl:complementOf" then equivalent_to complement_of(other)
              when "rdfs:subClassOf" then sub_class_of other
              when "subClassOfAll" then sub_class_of all_values_from(other, is_a: filler)
              when "dataSomeValuesFrom" then sub_class_of data_some_values_from(other, **filler)
              when "dataAllValuesFrom" then sub_class_of data_all_values_from(other, **filler)
              when "owl:disjointWith" then disjoint_with other
              when "owl:someValuesFrom" then equivalent_to some_values_from(on_property, is_a: other)
              when "owl:allValuesFrom" then equivalent_to all_values_from(on_property, is_a: other)
              when "owl:hasValue" then equivalent_to has_value(on_property, other)
              when "owl:minCardinality", "owl:maxCardinality", "owl:cardinality", "owl:maxQualifiedCardinality"
                rule = case predicate
                       when "owl:minCardinality" then min_cardinality(other, filler)
                       when "owl:maxCardinality" then max_cardinality(other, filler)
                       when "owl:maxQualifiedCardinality" then max_cardinality(other, filler, is_a: qualifier)
                       when "owl:cardinality" then exact_cardinality(other, filler)
                       end
                kind == "defined" ? equivalent_to(rule) : sub_class_of(rule)
              end
            end
          end
        end
      end
    end
  end
end
