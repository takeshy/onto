# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/regions"

class GraphTest < Minitest::Test
  Schema = Onto.define(prefix: "https://example.org/graph#") do
    concept :Menu do
      property :lists, domain: :Menu, range: :Drink, multiple: true, inverse_of: :listed_by
      property :published, type: :boolean, domain: :Menu
      def menu? = true
    end
    concept :FullMenu do
      sub_class_of :Menu
      equivalent_to some_values_from(:lists, is_a: :Product)
    end
    concept :Drink do
      sub_class_of :Product
      property :listed_by
      def drink? = true
    end
    concept :Product do
      disjoint_with :Menu
    end
  end

  def test_domain_range_and_inheritance_feed_classification
    world = Schema.new_world
    world.individual(:latte).listed_by = :board
    world.individual(:board)
    before = world.reason
    assert before[:board].menu?
    assert before[:latte].drink?
    assert_kind_of Schema::FullMenu, before[:board]
    assert_equal :range, before.evidence(:latte, :Drink).kind
    assert_equal :domain, before.evidence(:board, :Menu).kind
    assert_includes before.explain(:board, :FullMenu), "逆関係"
    assert_includes before.to_mermaid(:board, :Menu), '"domain"'
    refute_includes before.to_mermaid(:board, :Menu), '"inferred"'
    assert_includes before.to_turtle, ":lists rdfs:domain :Menu ."
    assert_includes before.to_turtle, ":lists rdfs:range :Drink ."
    refute_includes before.to_turtle, ":latte a :Drink"
    world[:latte].listed_by = nil
    after = world.reason
    refute_respond_to after[:board], :menu?
    assert_includes before.diff(after)[:latte].removed_methods, :drink?
    assert before[:latte].drink?
  end

  def test_absent_values_literal_false_and_unknown_references
    world = Schema.new_world
    item = world.individual(:board)
    item.lists = []
    assert_empty world.reason[:board].all_types
    item.published = false
    assert world.reason[:board].menu?
    item.published = nil
    item.lists = :unknown
    snap = world.reason
    assert snap[:board].menu?
    refute_kind_of Schema::FullMenu, snap[:board]
    assert_equal [:unknown], snap[:board].lists
    world.individual(:unknown, type: :Menu)
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_taxonomy_with_multiple_parents
    schema = Onto.define(prefix: "urn:t:") do
      concept(:Leaf) { sub_class_of :Left; sub_class_of :Right }
      concept(:Right) { sub_class_of :Root }
      concept(:Left) { sub_class_of :Root }
      concept :Root
    end
    assert_equal %i[Left Right], schema.children_of(:Root)
    assert_equal %i[Leaf Left Right], schema.descendants_of(:Root)
    assert_includes schema.taxonomy_to_mermaid, "c_Right --> c_Leaf"
    assert_raises(ArgumentError) { schema.children_of(:Missing) }
  end

  def test_inverse_range_on_a_registered_endpoint_does_not_require_the_other_record
    schema = Onto.define(prefix: "urn:g:") do
      concept :Place do
        property :inside, inverse_of: :contains
        property :contains, range: :Place
      end
    end
    world = schema.new_world
    world.individual(:kyoto).inside = :kansai
    before = world.reason
    assert_kind_of schema::Place, before[:kyoto]
    assert_equal :kansai, before[:kyoto].inside
    assert_includes before.explain(:kyoto, :Place), "逆関係"
    world.individual(:kansai)
    assert_kind_of schema::Place, world.reason[:kyoto]
    assert_equal [:kyoto], before.records.keys
  end

  def test_schema_errors
    [{ domain: :X }, { range: :X }, { type: :integer, range: :A }].each do |options|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:test:") { concept(:A) { property :link, **options } }
      end
    end
  end

  def test_direct_and_inferred_paths
    world = RegionsDemo.new_world
    snap = world.reason
    path = snap.shortest_path(:kyoto, :japan)
    assert_equal [:transitive], path.map(&:kind)
    assert_nil snap.shortest_path(:kyoto, :japan, inferred: false)
    assert_nil snap.shortest_path(:kyoto, :japan, via: :contains)
    assert_empty snap.shortest_path(:kyoto, :kyoto)
    world[:kansai].located_in = [:japan, :kyoto]
    world[:japan].located_in = :unknown
    path = world.reason.shortest_path(:kyoto, :unknown, via: [:located_in], inferred: false)
    assert_equal %i[kansai japan unknown], path.map(&:object)
    assert path.frozen?
    assert_raises(ArgumentError) { snap.shortest_path(:kyoto, :japan, via: :missing) }
  end
end
