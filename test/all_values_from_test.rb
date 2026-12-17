# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/library"

class AllValuesFromTest < Minitest::Test
  Library = LibraryDemo::Library

  def setup
    @world = LibraryDemo.new_world
  end

  def test_reverse_membership_feeds_forward_classification_and_retracts
    before = @world.reason
    assert_kind_of Library::Book, before[:work]
    assert_same before[:work], before[:featured].items.first
    assert_equal "『銀河鉄道の夜』", before[:work].citation
    assert_kind_of Library::BookList, before[:featured]
    assert_kind_of Library::HasBook, before[:books]
    assert_equal :universal_type, before.evidence(:work, :Book).kind
    assert_equal [:asserted, :value], before.evidence(:work, :Book).premises.map(&:kind)
    assert_includes before.explain(:featured, :BookList), ":books は :BookList"
    assert_includes before.explain_method(:work, :citation), "全称制約"
    assert_includes before.to_mermaid(:work, :Book), '"universal_type"'
    assert_includes before.to_mermaid(:featured, :BookList), '"inferred"'
    assert_includes before.to_turtle, "owl:allValuesFrom :Book"
    refute_includes before.closure_to_turtle, ":work a :Book ."
    refute_includes before.closure_to_turtle, ":featured a :BookList ."

    @world[:books].items = []
    after = @world.reason
    refute_kind_of Library::Book, after[:work]
    refute_respond_to after[:work], :citation
    refute_kind_of Library::BookList, after[:featured]
    refute_kind_of Library::HasBook, after[:books]
    assert_includes after.explain_not(:featured, :BookList), "未確定"
    assert_includes after.to_mermaid(:featured, :BookList), "未確定"
    assert_equal "『銀河鉄道の夜』", before[:books].items.first.citation
  end

  def test_forward_direction_requires_closure_parent_and_all_targets
    @world[:books].items = []
    @world[:work].assert_type!(:Book)
    @world[:featured].open_property!(:items)
    assert_includes @world.reason.explain_not(:featured, :BookList), "未閉鎖"
    @world[:featured].close_property!(:items)
    @world[:featured].items = [:work, :missing]
    assert_includes @world.reason.explain_not(:featured, :BookList), "未登録"
    @world.individual(:missing, type: :Film)
    snap = @world.reason
    assert_includes snap.explain_not(:featured, :BookList), "反例"
    refute_includes snap.to_mermaid(:featured, :BookList), '"inferred"'
    @world[:featured].items = []
    assert_kind_of Library::BookList, @world.reason[:featured]
    @world[:featured].retract_type!(:Collection)
    refute_kind_of Library::BookList, @world.reason[:featured]
  end

  def test_open_membership_only_types_registered_targets_and_detects_conflicts
    @world[:books].items = [:unknown]
    snap = @world.reason
    assert_equal [:unknown], snap[:books].items
    refute snap.individuals.key?(:unknown)
    @world.individual(:unknown, type: :Film)
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, ":unknown"
  end

  def test_ancestor_constraints_propagate_through_inverse_edges_and_cycles
    schema = Onto.define(prefix: "urn:chain:") do
      concept :Start do
        sub_class_of :Node
        equivalent_to all_values_from(:links, is_a: :Child)
      end
      concept(:Child) { sub_class_of :Start }
      concept :Node do
        property :links, inverse_of: :back, multiple: true
        property :back, multiple: true
        property :parts, multiple: true
        equivalent_to all_values_from(:parts, not_a: :Banned)
      end
      concept :Banned
    end
    w = schema.new_world
    w.individual(:last).parts = [:part]
    w.individual(:part)
    w.individual(:mid).back = [:first]
    w[:mid].links = [:last]
    w.individual(:first, type: :Start)
    w[:last].links = [:mid]
    snapshot = w.reason
    assert_kind_of schema::Child, snapshot[:last]
    assert_kind_of schema::Node, snapshot[:mid]
    assert_includes snapshot.explain_not(:part, :Banned), "逆関係"
    assert_includes snapshot.explain_not(:part, :Banned), ":first"
    w[:part].assert_type!(:Banned)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_a_closed_list_does_not_seed_a_cycle_without_type_evidence
    schema = Onto.define(prefix: "urn:loop:") do
      concept :Node do
        property :next_node
        equivalent_to all_values_from(:next_node, is_a: :Node)
      end
    end
    w = schema.new_world
    w.individual(:a).next_node = :b
    w.individual(:b).next_node = :a
    w[:a].close_property!(:next_node)
    w[:b].close_property!(:next_node)
    assert_empty w.reason.instances_of(:Node)
    w[:a].assert_type!(:Node)
    assert_kind_of schema::Node, w.reason[:b]
  end

  def test_domain_seeds_propagation_and_conflicting_rules_are_inconsistent
    schema = Onto.define(prefix: "urn:domain:") do
      concept :Allowed do
        property :values, domain: :Allowed, multiple: true
        equivalent_to all_values_from(:values, is_a: :Member)
      end
      concept(:Denied) { equivalent_to all_values_from(:values, not_a: :Member) }
      concept :Member
    end
    w = schema.new_world
    w.individual(:holder).values = [:x]
    w.individual(:x)
    assert_includes w.reason.explain(:x, :Member), "domain"
    w[:holder].assert_type!(:Denied)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_counterexamples_prove_two_collections_distinct
    @world.individual(:films, type: :Collection).items = [:film]
    @world.individual(:film, type: :Film)
    snapshot = @world.reason
    assert snapshot.different?(:films, :books)
    assert_includes snapshot.difference_evidence(:films, :books).to_text, ":Film"
    @world[:film].retract_type!(:Film)
    refute @world.reason.different?(:films, :books)
  end

  def test_exactly_one_valid_filler_is_required
    [{}, { is_a: :C, not_a: :C }, { is_a: :Missing }, { is_a: nil }, { other: :C }].each do |options|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:bad:") do
          concept :C do
            property :items
            equivalent_to all_values_from(:items, **options)
          end
        end
      end
    end
    assert_raises(ArgumentError) do
      Onto.define(prefix: "urn:literal:") do
        concept :C do
          property :label, type: :string
          equivalent_to all_values_from(:label, is_a: :C)
        end
      end
    end
  end
end
