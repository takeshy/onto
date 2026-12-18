# frozen_string_literal: true

require "digest/sha2"
require "json"

module Onto
  # 保存した事実の解釈に使う宣言だけを比較する。注釈や Ruby の実装は含めない。
  module SchemaFingerprint
    module_function

    def compute(schema)
      concepts = schema.concepts.sort.map do |name, meta|
        return nil unless meta.requirements.all? { |r| r.respond_to?(:schema_key) || r.respond_to?(:to_turtle_expr) }

        [name, meta.parents.uniq.sort, axioms(meta.axioms), axioms(meta.restrictions), meta.keys]
      end
      properties = schema.properties.sort.map do |name, prop|
        [name, prop.type, prop.multiple, prop.vocabulary, schema.inverses[name], prop.super_properties,
         prop.domain, prop.range, prop.functional, prop.inverse_functional, prop.symmetric, prop.transitive,
         prop.asymmetric, prop.reflexive, prop.irreflexive]
      end
      vocabularies = schema.vocabularies.sort.map do |name, vocab|
        terms = vocab.terms.sort.map do |key, term|
          [key, term.broader.map { |other| [other.vocabulary.name, other.name] }.sort]
        end
        [name, terms]
      end
      declarations = [schema.prefix, schema.version, concepts, properties, vocabularies,
                      schema.disjoint_pairs.sort, schema.disjoint_property_pairs.sort, schema.property_chains]
      Digest::SHA256.hexdigest(JSON.generate(declarations)).freeze
    end

    def axioms(rules)
      rules.map do |rule|
        rule.respond_to?(:schema_key) ? rule.schema_key : [rule.class.name, rule.to_turtle_expr.freeze].freeze
      end.uniq.sort_by { |key| JSON.generate(key) }.freeze
    end
  end
end
