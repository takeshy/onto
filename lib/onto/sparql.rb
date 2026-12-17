# frozen_string_literal: true

require "sparql"

module Onto
  module Sparql
    # クエリを実行する前に構文木を検査する。文字列リテラルやコメントは対象外。
    UNSUPPORTED = [
      SPARQL::Algebra::Operator::Dataset, SPARQL::Algebra::Operator::Service,
      SPARQL::Algebra::Operator::Construct, SPARQL::Algebra::Operator::Describe
    ].freeze
    private_constant :UNSUPPORTED

    module_function

    def query(snapshot, text, inferred:)
      raise ArgumentError, "クエリは文字列で指定してください" unless text.is_a?(String)

      prefixes = { nil => RDF::URI(snapshot.schema.prefix), rdf: RDF.to_uri, rdfs: RDF::RDFS.to_uri,
                   owl: RDF::OWL.to_uri, xsd: RDF::XSD.to_uri, skos: RDF::URI("http://www.w3.org/2004/02/skos/core#"),
                   dcterms: RDF::URI("http://purl.org/dc/terms/") }
      query = SPARQL.parse(text, prefixes: prefixes, validate: true, logger: false)
      check_operator!(query)
      query.descendants { |node| check_operator!(node) } if query.respond_to?(:descendants)
      result = snapshot.to_rdf_graph(inferred: inferred).query(query)
      result.is_a?(RDF::Literal::Boolean) ? result.object : result
    rescue EBNF::PEG::Parser::Error => e
      raise ArgumentError, "SPARQL の構文が不正です: #{e.message}"
    end

    def check_operator!(node)
      return unless UNSUPPORTED.any? { |operator| node.is_a?(operator) }

      raise ArgumentError, "ローカルの SELECT と ASK のみ指定できます（FROM、SERVICE は使用できません）"
    end
  end
end
