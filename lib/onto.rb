# frozen_string_literal: true

require "set"

require_relative "onto/version"
require_relative "onto/axioms/contradictions"
require_relative "onto/axioms/parent"
require_relative "onto/axioms/class_expression"
require_relative "onto/axioms/union_of"
require_relative "onto/axioms/intersection_of"
require_relative "onto/axioms/complement_of"
require_relative "onto/axioms/filler"
require_relative "onto/axioms/universal"
require_relative "onto/axioms/all_values_from"
require_relative "onto/axioms/all_values_from_not"
require_relative "onto/axioms/some_values_from"
require_relative "onto/axioms/has_value"
require_relative "onto/axioms/data_range"
require_relative "onto/axioms/data_values_from"
require_relative "onto/axioms/data_cardinality"
require_relative "onto/data_bounds"
require_relative "onto/object_bounds"
require_relative "onto/property_bounds"
require_relative "onto/axioms/cardinality"
require_relative "onto/axioms/min_cardinality"
require_relative "onto/axioms/max_cardinality"
require_relative "onto/axioms/exact_cardinality"
require_relative "onto/axioms/denied_restriction"
require_relative "onto/cardinality_implications"
require_relative "onto/annotation"
require_relative "onto/vocabulary"
require_relative "onto/concept"
require_relative "onto/property"
require_relative "onto/value_match"
require_relative "onto/definition_index"
require_relative "onto/schema_analysis"
require_relative "onto/taxonomy"
require_relative "onto/schema_fingerprint"
require_relative "onto/schema"
require_relative "onto/fact_sources"
require_relative "onto/record"
require_relative "onto/storage"
require_relative "onto/method_resolution"
require_relative "onto/projected_individual"
require_relative "onto/evidence"
require_relative "onto/evidence_index"
require_relative "onto/conflict"
require_relative "onto/identity"
require_relative "onto/relation_closure"
require_relative "onto/negative_relations"
require_relative "onto/relations"
require_relative "onto/fact_diff"
require_relative "onto/fact_table"
require_relative "onto/compact_diff"
require_relative "onto/merge"
require_relative "onto/diff"
require_relative "onto/schema_diff"
require_relative "onto/semantic_diff"
require_relative "onto/preview"
require_relative "onto/schema_preview"
require_relative "onto/distinctness"
require_relative "onto/context"
require_relative "onto/consistency"
require_relative "onto/reasoner"
require_relative "onto/incremental"
require_relative "onto/repairs"
require_relative "onto/repair_diagnostics"
require_relative "onto/repair_order"
require_relative "onto/repair_goal"
require_relative "onto/repair_protection"
require_relative "onto/repair_policy"
require_relative "onto/repair_recheck"
require_relative "onto/proof_set"
require_relative "onto/world"
require_relative "onto/timeline"
require_relative "onto/timeline_review"
require_relative "onto/timeline_storage"
require_relative "onto/query"
require_relative "onto/snapshot"
require_relative "onto/validation"
require_relative "onto/contract"
require_relative "onto/spec"
require_relative "onto/exporters/turtle"
require_relative "onto/exporters/timeline_turtle"
require_relative "onto/exporters/shacl"
require_relative "onto/exporters/mermaid"

module Onto
  class Fragment
    attr_reader :name

    def initialize(name, &definition)
      raise ArgumentError, "fragment に定義ブロックが必要です" unless definition

      @name = Onto.name!(name)
      @definition = definition
      freeze
    end

    def apply(schema)
      schema.module_eval(&@definition)
    end
  end

  def self.fragment(name, &block) = Fragment.new(name, &block)

  def self.profile(schema, &block)
    Validation::Profile.new(schema, &block)
  end

  def self.define(prefix:, fragments: [], &block)
    raise ArgumentError, "fragments は配列で指定してください" unless fragments.is_a?(Array)

    schema = Module.new.extend(SchemaMethods)
    schema.init_schema(prefix)
    schema.import(*fragments)
    schema.module_eval(&block) if block
    schema.finalize!
  end

  # Turtle のローカル名と Mermaid のノード ID に共通で使える名前に絞る。
  def self.name!(value)
    return value if value.is_a?(Symbol) && /\A[[:alnum:]_][[:alnum:]_-]*\z/.match?(value.to_s)

    raise ArgumentError, "名前は文字・数字・_・- からなる Symbol で、先頭の - は使えません: #{value.inspect}"
  end
end
