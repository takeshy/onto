# frozen_string_literal: true

require "digest"
require "json"
require "rdf/rdfxml"
require "rexml/document"
require "strscan"
require_relative "../test/w3c/manifest"

# 開発時だけ使う。固定した W3C アーカイブの選択済みケースに限る。
module W3C
  class Extractor
    TEST = "http://www.w3.org/2007/OWL/testOntology#"
    VOCABULARIES = { RDF.to_uri.to_s => "rdf", RDF::RDFS.to_uri.to_s => "rdfs", RDF::OWL.to_uri.to_s => "owl" }.freeze

    def extract(data)
      raise "Unexpected archive (expected #{SHA256} from #{SOURCE})" unless Digest::SHA256.hexdigest(data) == SHA256

      cases = {}
      REXML::Document.new(data).root.elements.each("test:TestCase") do |test|
        id = test.elements["test:identifier"].text
        next unless IDS.include?(id)

        raise "Duplicate case #{id}" if cases.key?(id)
        raise "Not Approved/DIRECT: #{id}" unless resources(test, "test:status").include?("#{TEST}Approved") &&
                                                resources(test, "test:semantics").include?("#{TEST}DIRECT")

        @names = {}
        types = resources(test, "rdf:type")
        xml = test.elements["test:rdfXmlPremiseOntology"]
        premise = xml ? triples(xml.text) : integer_premise(test.elements["test:fsPremiseOntology"].text)
        expected = if types.include?("#{TEST}InconsistencyTest")
                     "InconsistencyTest"
                   elsif types.include?("#{TEST}PositiveEntailmentTest") && types.include?("#{TEST}ConsistencyTest")
                     triples(test.elements["test:rdfXmlConclusionOntology"].text)
                   elsif types.include?("#{TEST}NegativeEntailmentTest") && types.include?("#{TEST}ConsistencyTest")
                     non_entailment(test.elements["test:rdfXmlNonConclusionOntology"].text)
                   elsif types.include?("#{TEST}ConsistencyTest")
                     "ConsistencyTest"
                   else
                     raise "Unsupported test type: #{id}"
                   end
        cases[id] = { creator: test.elements["test:creator"].text, premise: premise, expected: expected }
      end
      rows = IDS.map { |id| "  #{JSON.generate(id)}: #{JSON.generate(cases.fetch(id))}" }
      "{\n#{rows.join(",\n")}\n}\n"
    end

    private

    # 整数の 2 件は Functional Syntax のみ。未対応の式を読み飛ばさずに検査する。
    def integer_premise(text)
      scanner = StringScanner.new(text)
      scanner.skip(/\s*Prefix\(:=<http:\/\/example\.org\/>\)\s*Prefix\(xsd:=<http:\/\/www\.w3\.org\/2001\/XMLSchema#>\)\s*Ontology\(/) ||
        raise("Unexpected integer premise")
      rows = []
      loop do
        scanner.skip(/\s*/)
        break if scanner.skip(/\)\s*\z/)
        next if scanner.skip(/Declaration\((?:NamedIndividual|DataProperty|Class)\(:\w+\)\)/)

        if scanner.scan(/ClassAssertion\(:(\w+)\s+:(\w+)\)/)
          rows << [scanner[2], "rdf:type", scanner[1]]
        elsif scanner.scan(/SubClassOf\(:(\w+)\s+Data(Some|All)ValuesFrom\(:(\w+)\s+/)
          owner, quantifier, prop = scanner.captures
          facets = integer_facets(scanner)
          raise "Unclosed data restriction" unless scanner.skip(/\s*\)\s*\)/)

          rows << [owner, "data#{quantifier}ValuesFrom", prop, facets]
        else
          raise "Unsupported expression: #{scanner.peek(60)}"
        end
      end
      rows
    end

    def integer_facets(scanner)
      if scanner.scan(/DatatypeRestriction\(xsd:integer\s+xsd:(min|max)Inclusive\s+"(\d+)"\^\^xsd:integer\s*\)/)
        { (scanner[1] == "min" ? "gte" : "lte") => Integer(scanner[2]) }
      elsif scanner.scan(/DataOneOf\("(\d+)"\^\^xsd:integer\s+"(\d+)"\^\^xsd:integer\)/)
        # 連続した整数 2 値だけは、同じ値集合を閉区間で表せる。
        low, high = scanner.captures.map(&:to_i).sort
        raise "Noncontiguous integer enumeration" unless high == low + 1

        { "gte" => low, "lte" => high }
      else
        raise "Unsupported integer range"
      end
    end

    def resources(test, name)
      test.elements.to_a(name).map { |element| element.attributes["rdf:resource"] }
    end

    # 同一ケースの前提・結論で別々の IRI が同名に潰れたら中止する。
    def name(term)
      raise "Unsupported term: #{term}" unless term.uri?

      iri = term.to_s
      base, separator, local = iri.rpartition(%r{[/#]})
      prefix = VOCABULARIES[base + separator]
      return "#{prefix}:#{local}" if prefix

      raise "Unsupported IRI: #{iri}" if base.empty? || !/\A[A-Za-z]\w*\z/.match?(local)
      raise "IRI collision: #{iri}" unless (@names[local] ||= iri) == iri

      local
    end

    def logical_graph(xml)
      graph = RDF::Graph.new << RDF::RDFXML::Reader.new(xml, library: :rexml, validate: true)
      declarations = [RDF::OWL.Ontology, RDF::OWL.Class, RDF::OWL.Thing, RDF::OWL.ObjectProperty,
                      RDF::OWL.DatatypeProperty, RDF::OWL.NamedIndividual]
      graph.query({ predicate: RDF.type }).to_a.each do |statement|
        # 反射性の前提では、辺を持たない個体の宣言も必要。
        next if statement.object == RDF::OWL.NamedIndividual && graph.query({ object: RDF::OWL.ReflexiveProperty }).any?

        graph.delete(statement) if declarations.include?(statement.object)
      end
      graph
    end

    def non_entailment(xml)
      graph = logical_graph(xml)
      if graph.count == 1 && graph.first.predicate == RDF::OWL.sameAs
        return { notEntailed: [name(graph.first.subject), "owl:sameAs", name(graph.first.object)] }
      end
      if graph.count == 1 && graph.first.predicate == RDF.type && graph.first.object == RDF::OWL.TransitiveProperty
        return { notEntailed: [name(graph.first.subject), "rdf:type", "owl:TransitiveProperty"] }
      end

      # WebOnt-allValuesFrom-002 の空白ノードは「ある C が p の値」という存在量化。
      edge = graph.find { |st| st.subject.uri? && st.object.node? }
      type = graph.first_object([edge.object, RDF.type, nil]) if edge
      raise "Unsupported non-conclusion" unless graph.count == 2 && type&.uri?

      { notEntailed: [name(edge.subject), "someValuesFrom", name(edge.predicate), name(type)] }
    end

    QUALIFIED = [RDF::OWL.minQualifiedCardinality, RDF::OWL.maxQualifiedCardinality].freeze
    CARDINALITIES = ([RDF::OWL.minCardinality, RDF::OWL.maxCardinality, RDF::OWL.cardinality] + QUALIFIED).freeze

    # 選択した個数制約は名前付き、部分クラスの必要条件、個体への直接の制約のいずれか。
    def extract_counts(graph, rows)
      graph.query({ predicate: RDF::RDFS.subClassOf }).to_a.each do |st|
        list = graph.first_object([st.object, RDF::OWL.intersectionOf, nil])
        next unless list

        graph.delete(st, [st.object, RDF::OWL.intersectionOf, list])
        RDF::List.new(subject: list, graph: graph).each { |node| graph << [st.subject, st.predicate, node] }
      end
      graph.select { |st| CARDINALITIES.include?(st.predicate) }.each do |st|
        node = st.subject
        prop = graph.first_object([node, RDF::OWL.onProperty, nil])
        count = Integer(st.object.to_s)
        raise "Invalid cardinality" unless prop && count >= 0

        if node.uri?
          owner, kind = node, "defined"
        else
          links = graph.query({ object: node }).select { |link| [RDF.type, RDF::RDFS.subClassOf].include?(link.predicate) }
          raise "Unsupported cardinality owner" unless links.one?

          owner = links.first.subject
          kind = links.first.predicate == RDF.type ? "member" : "required"
          graph.delete(links.first)
        end
        row = [name(owner), name(st.predicate), name(prop), count, kind]
        if QUALIFIED.include?(st.predicate)
          qualifier = graph.first_object([node, RDF::OWL.onClass, nil])
          raise "Missing named owl:onClass" unless qualifier&.uri?

          row << name(qualifier)
          graph.delete([node, RDF::OWL.onClass, qualifier])
        end
        rows << row
        graph.delete(st, [node, RDF.type, RDF::OWL.Restriction], [node, RDF::OWL.onProperty, prop])
      end
    end

    # WebOnt-description-logic-024/025 の積集合を複数の同値定義に展開する。
    def extract_existentials(graph, rows)
      graph.query({ predicate: RDF::OWL.equivalentClass }).to_a.each do |link|
        list = graph.first_object([link.object, RDF::OWL.intersectionOf, nil])
        raise "Expected an intersection" unless list

        owner = name(link.subject)
        RDF::List.new(subject: list, graph: graph).each do |node|
          negative = graph.first_object([node, RDF::OWL.complementOf, nil])
          if negative
            rows << [owner, "owl:complementOf", name(negative)]
            graph.delete([node, RDF::OWL.complementOf, negative])
            next
          end

          path = []
          while node.node?
            prop = graph.first_object([node, RDF::OWL.onProperty, nil])
            target = graph.first_object([node, RDF::OWL.someValuesFrom, nil])
            raise "Unsupported intersection member" unless prop && target

            path << name(prop)
            graph.delete([node, RDF.type, RDF::OWL.Restriction], [node, RDF::OWL.onProperty, prop],
                         [node, RDF::OWL.someValuesFrom, target])
            node = target
          end
          raise "Missing existential restriction" if path.empty?

          rows << [owner, "somePath", path, name(node)]
        end
        graph.delete(link, [link.object, RDF::OWL.intersectionOf, list])
        witnesses = graph.query({ predicate: RDF.type, object: link.subject }).select { |st| st.subject.node? }
        raise "Expected one anonymous individual" unless witnesses.one?

        rows << ["witness", "rdf:type", owner]
        graph.delete(witnesses.first)
      end
    end

    def extract_negatives(graph, rows)
      # rdfbased-sem-npa-* は型宣言なしで三つの述語だけを使う。
      graph.query({ predicate: RDF::OWL.sourceIndividual }).to_a.each do |st|
        node = st.subject
        source = st.object
        prop = graph.first_object([node, RDF::OWL.assertionProperty, nil])
        target = graph.first_object([node, RDF::OWL.targetIndividual, nil])
        if target
          rows << [name(source), "negativeObject", name(prop), name(target)]
          graph.delete([node, RDF::OWL.targetIndividual, target])
        else
          value = graph.first_object([node, RDF::OWL.targetValue, nil])
          raise "Unexpected data value" unless [RDF::XSD.integer, RDF::XSD.string].include?(value.datatype)

          rows << [name(source), "negativeData", name(prop), value.object]
          graph.delete([node, RDF::OWL.targetValue, value])
        end
        graph.delete(st, [node, RDF.type, RDF::OWL.NegativePropertyAssertion], [node, RDF::OWL.assertionProperty, prop])
      end
    end

    def triples(xml)
      graph = logical_graph(xml)
      rows = []
      extract_negatives(graph, rows)
      extract_counts(graph, rows)
      extract_existentials(graph, rows)
      # 匿名の全称制約を部分クラスの必要条件として保持する。
      graph.query({ predicate: RDF::RDFS.subClassOf }).to_a.each do |statement|
        node = statement.object
        next unless node.node?

        prop = graph.first_object([node, RDF::OWL.onProperty, nil])
        type = graph.first_object([node, RDF::OWL.allValuesFrom, nil])
        raise "Unsupported subclass restriction" unless prop && type

        rows << [name(statement.subject), "subClassOfAll", name(prop), name(type)]
        graph.delete(statement, [node, RDF.type, RDF::OWL.Restriction],
                     [node, RDF::OWL.onProperty, prop], [node, RDF::OWL.allValuesFrom, type])
      end
      graph.each_statement do |statement|
        s, p, o = statement.to_triple
        # 宣言は残りの公理に現れる名前から復元する。
        next if p == RDF.type && [RDF::OWL.AllDisjointClasses, RDF::OWL.AllDifferent, RDF::OWL.AllDisjointProperties].include?(o)
        next if [RDF.first, RDF.rest].include?(p)
        next if p == RDF::OWL.complementOf && s.node? # rdf:type の目的語として処理する。

        if [RDF::OWL.unionOf, RDF::OWL.disjointUnionOf, RDF::OWL.intersectionOf].include?(p)
          members = RDF::List.new(subject: o, graph: graph).map { |item| name(item) }
          raise "Invalid class expression" if members.uniq.size < 2

          rows << [name(s), p == RDF::OWL.intersectionOf ? "owl:intersectionOf" : "owl:unionOf", members]
          if p == RDF::OWL.disjointUnionOf
            members.combination(2) { |a, b| rows << [a, "owl:disjointWith", b] }
          end
        elsif p == RDF::OWL.hasKey
          key = RDF::List.new(subject: o, graph: graph).map { |item| name(item) }
          raise "Empty key" if key.empty?

          rows << [name(s), name(p), key]
        elsif o.literal? && o.datatype == RDF::XSD.string
          rows << [name(s), "stringValue", name(p), o.to_s]
        elsif o.literal? && o.datatype == RDF::XSD.integer
          rows << [name(s), "integerValue", name(p), o.object]
        elsif p == RDF::OWL.propertyChainAxiom
          path = RDF::List.new(subject: o, graph: graph).map { |step| name(step) }
          raise "Invalid property chain" if path.size < 2

          rows << [name(s), name(p), path]
        elsif [RDF::OWL.members, RDF::OWL.distinctMembers].include?(p)
          kind = graph.first_object([s, RDF.type, nil])
          relation = case kind
                     when RDF::OWL.AllDisjointClasses then "owl:disjointWith"
                     when RDF::OWL.AllDifferent then "owl:differentFrom"
                     when RDF::OWL.AllDisjointProperties then "owl:propertyDisjointWith"
                     else raise "Unsupported list owner #{kind}"
                     end
          members = RDF::List.new(subject: o, graph: graph).map { |item| name(item) }
          raise "Expected at least two members" if members.size < 2

          members.combination(2) { |a, b| rows << [a, relation, b] }
        elsif p == RDF.type && o.node?
          rows << [name(s), "notType", name(graph.first_object([o, RDF::OWL.complementOf, nil]))]
        else
          rows << [name(s), name(p), name(o)]
        end
      end
      raise "No logical statements" if rows.empty?

      rows.sort
    end
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV.shift || abort("Usage: bundle exec ruby script/extract_w3c.rb ARCHIVE [--check]")
  data = W3C::Extractor.new.extract(File.binread(path))
  case ARGV
  when [] then File.binwrite(W3C::FIXTURE, data)
  when ["--check"]
    abort "W3C fixture differs" unless File.binread(W3C::FIXTURE).gsub("\r\n", "\n") == data
  else abort "Expected --check or no option"
  end
  puts "#{W3C::IDS.size} W3C cases: #{W3C::FIXTURE}"
end
