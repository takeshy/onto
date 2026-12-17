# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/regions"

class RelationsTest < Minitest::Test
  Regions = RegionsDemo::Regions

  def setup
    @world = RegionsDemo.new_world
  end

  def test_inverse_edges_feed_transitivity_and_then_type_inference
    snapshot = @world.reason
    city = snapshot[:kyoto]
    assert_equal [snapshot[:kansai], snapshot[:japan]], city.located_in
    assert_equal [snapshot[:kansai], city], snapshot[:japan].contains
    assert_same city, snapshot[:kansai].contains.first
    assert_kind_of Regions::InsideCountry, city
    assert_equal "国内", city.country_badge
    assert_equal %i[kansai kyoto], snapshot.subjects(:located_in, :japan).map(&:id).sort
    assert_equal %i[japan kansai], snapshot.subjects(:contains, city).map(&:id).sort
    assert_equal [:kansai], @world[:kyoto].located_in
    assert_nil snapshot.records[:kansai].props[:located_in]
    assert_equal({ located_in: [:japan] }, snapshot.inferred_properties(:kyoto))
    assert_raises(FrozenError) { snapshot.inferred_properties(:kyoto)[:located_in].clear }
    assert_raises(FrozenError) { city.located_in.clear }
  end

  def test_explanations_follow_both_rules_and_turtle_only_serializes_assertions
    snapshot = @world.reason
    proof = snapshot.relation_evidence(:kyoto, :located_in, :japan)
    assert_equal :transitive, proof.kind
    assert_equal %i[value inverse], proof.premises.map(&:kind)
    assert_includes proof.to_mermaid, "逆関係"
    assert_includes snapshot.explain_method(:kyoto, :country_badge), "推移関係"
    assert_includes snapshot.to_mermaid(:kyoto, :InsideCountry), "i_japan"
    assert_equal :value, snapshot.relation_evidence(:japan, :contains, :kansai).kind
    assert_nil snapshot.relation_evidence(:japan, :located_in, :kyoto)
    assert_includes snapshot.to_turtle, ":located_in owl:inverseOf :contains ."
    assert_includes snapshot.to_turtle, ":located_in a owl:TransitiveProperty ."
    facts = snapshot.closure_to_turtle
    assert_includes facts, ":kyoto :located_in :kansai ."
    assert_includes facts, ":japan :contains :kansai ."
    refute_includes facts, ":kyoto :located_in :japan ."
    refute_includes facts, ":japan :contains :kyoto ."
    refute_includes facts, ":kyoto a :InsideCountry ."
  end

  def test_retraction_removes_indirect_edges_and_methods_from_the_new_snapshot
    before = @world.reason
    @world[:japan].contains = []
    after = @world.reason
    assert_equal [:kansai], after[:kyoto].located_in.map(&:id)
    assert_empty after.subjects(:located_in, :japan)
    refute_respond_to after[:kyoto], :country_badge
    assert_equal "国内", before[:kyoto].country_badge
    assert_same before[:japan], before[:kyoto].located_in.last
    change = before.diff(after)[:kyoto]
    assert_empty change.changed_properties
    assert_equal [[:japan], nil], change.changed_inferred_properties[:located_in]
    assert_equal [:country_badge], change.removed_methods
  end

  def test_cycles_and_multiple_paths_reach_a_fixed_point
    @world[:japan].located_in = :kyoto
    @world[:kyoto].located_in = [:kansai, :japan]
    snapshot = @world.reason
    snapshot.individuals.each_value do |region|
      assert_equal %i[japan kansai kyoto], region.located_in.map(&:id).sort
      assert_equal %i[japan kansai kyoto], region.contains.map(&:id).sort
    end
    assert_equal :value, snapshot.relation_evidence(:kyoto, :located_in, :japan).kind
    assert_includes snapshot.relation_evidence(:kyoto, :located_in, :kyoto).to_text, "推移関係"
  end

  def test_inverse_changes_are_visible_even_when_types_stay_the_same
    profile = Onto.profile(Regions) { target(:Region) { required :contains } }
    before = @world.reason
    assert_equal [:kyoto], before[:kansai].contains.map(&:id)
    assert_includes profile.validate(before).violations.map(&:id), :kansai
    @world[:kyoto].located_in = []
    change = before.diff(@world.reason)[:kansai]
    assert change.changed?
    assert_empty change.removed_types
    assert_empty change.changed_properties
    assert_equal [[:kyoto], nil], change.changed_inferred_properties[:contains]
  end

  def test_closed_count_uses_the_asserted_list_as_an_upper_bound
    schema = Onto.define(prefix: "https://example.org/items#") do
      concept :Item do
        property :links, inverse_of: :back
        property :back
      end
      concept(:Pair) { equivalent_to min_cardinality(:links, 2) }
    end
    world = schema.new_world
    item = world.individual(:item, type: :Item)
    item.links = :a
    item.close_property!(:links)
    world.individual(:b, type: :Item).back = :item
    snapshot = world.reason
    assert_equal [:b], snapshot.inferred_properties(:item)[:links]
    assert_includes snapshot.explain_not(:item, :Pair), "最大 1 個"
    item.assert_type!(:Pair)
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_inferred_universal_condition_preserves_the_original_closure
    schema = Onto.define(prefix: "https://example.org/drink#") do
      concept :Drink do
        property :ingredients, multiple: true, inverse_of: :used_in
      end
      concept :Plant do
        property :used_in
        disjoint_with :Milk
      end
      concept :Milk
      concept :DairyFree do
        sub_class_of :Drink
        equivalent_to all_values_from(:ingredients, not_a: :Milk)
      end
    end
    world = schema.new_world
    drink = world.individual(:drink, type: :Drink)
    world.individual(:a, type: :Plant)
    world.individual(:b, type: :Plant).used_in = :drink
    drink.ingredients = [:a]
    drink.close_property!(:ingredients)
    snapshot = world.reason
    assert_kind_of schema::DairyFree, snapshot[:drink]
    assert_includes snapshot.explain(:drink, :DairyFree), "逆関係"
    assert_includes snapshot.closure_to_turtle, "owl:oneOf ( :a )"
  end

  def test_unregistered_targets_and_registration_order
    world = Regions.new_world
    world.individual(:japan, type: :Country).contains = :kansai
    world.individual(:kyoto, type: :Region).located_in = :kansai
    early = world.reason
    assert_includes early[:kyoto].located_in, :kansai
    refute early.individuals.key?(:kansai)
    world.individual(:kansai, type: :Region)
    snapshot = world.reason
    expected = @world.reason
    snapshot.individuals.each do |id, item|
      assert_equal expected[id].all_types.sort, item.all_types.sort
      assert_equal expected.inferred_properties(id), snapshot.inferred_properties(id)
    end
    assert_includes early[:kyoto].located_in, :kansai
  end

  def test_closed_properties_distinguish_unknown_identity_from_known_difference
    @world[:kyoto].close_property!(:located_in)
    before = @world.reason
    assert_equal [:japan], before.inferred_properties(:kyoto)[:located_in]
    assert_includes before.closure_to_turtle, "owl:oneOf ( :kansai )"
    @world.assert_different!(:kansai, :japan)
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, ":kyoto"
    assert_includes error.message, ":japan"
    @world[:kyoto].open_property!(:located_in)
    assert_kind_of Regions::InsideCountry, @world.reason[:kyoto]
    @world[:kansai].close_property!(:contains)
    assert_raises(Onto::InconsistencyError) { @world.reason }
  end

  def test_closure_conflicts_use_types_inferred_at_the_fixed_point
    schema = Onto.define(prefix: "https://example.org/mix#") do
      concept :Drink do
        property :ingredients, inverse_of: :used_in, multiple: true
      end
      concept :Milk
      concept :Plant do
        property :used_in
        property :roots
        equivalent_to min_cardinality(:roots, 1)
        disjoint_with :Milk
      end
    end
    world = schema.new_world
    drink = world.individual(:drink, type: :Drink)
    drink.ingredients = [:milk]
    drink.close_property!(:ingredients)
    world.individual(:milk, type: :Milk)
    plant = world.individual(:plant, type: [])
    plant.used_in = :drink
    assert_equal [:plant], world.reason.inferred_properties(:drink)[:ingredients]
    plant.roots = :root
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_inverse_values_are_checked_for_cardinality_and_universal_counterexamples
    schema = Onto.define(prefix: "https://example.org/drink#") do
      concept(:Drink) { property :ingredients, multiple: true }
      concept(:Milk) { property :used_in, inverse_of: :ingredients }
      concept :Blend do
        sub_class_of :Drink
        equivalent_to min_cardinality(:ingredients, 2)
      end
      concept :DairyFree do
        sub_class_of :Drink
        equivalent_to all_values_from(:ingredients, not_a: :Milk)
      end
    end
    world = schema.new_world
    drink = world.individual(:drink, type: :Drink)
    drink.ingredients = [:coffee]
    world.individual(:milk, type: :Milk).used_in = :drink
    world.assert_different!(:coffee, :milk)
    snapshot = world.reason
    assert_kind_of schema::Blend, snapshot[:drink]
    assert_includes snapshot.explain(:drink, :Blend), "逆関係"
    assert_includes snapshot.explain_not(:drink, :DairyFree), "反例: :milk"
    drink.assert_type!(:DairyFree)
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_single_value_projection_and_self_inverse
    schema = Onto.define(prefix: "https://example.org/friends#") do
      concept(:Person) { property :friend, multiple: false, inverse_of: :friend }
    end
    world = schema.new_world
    world.individual(:a, type: :Person).friend = :b
    world.individual(:b, type: :Person)
    snapshot = world.reason
    assert_same snapshot[:a], snapshot[:b].friend
    world.individual(:c, type: :Person).friend = :b
    assert_raises(ArgumentError) { world.reason }
  end

  def test_invalid_or_conflicting_relation_declarations
    invalid = [
      { type: :integer, transitive: true },
      { type: :string, inverse_of: :q },
      { transitive: :yes },
      { inverse_of: :missing },
      { inverse_of: :q }
    ]
    invalid.each do |options|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "https://example.org/invalid#") do
          concept :Item do
            property :p, **options
            property :q, type: :boolean
          end
        end
      end
    end
    assert_raises(ArgumentError) do
      Onto.define(prefix: "https://example.org/invalid#") do
        concept :Item do
          property :p, inverse_of: :q
          property :q, inverse_of: :r
          property :r
        end
      end
    end
  end
end
