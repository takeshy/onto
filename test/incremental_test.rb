# frozen_string_literal: true

require_relative "test_helper"

class IncrementalTest < CafeTest
  def test_component_retraction_proofs_and_fresh_projection
    CafeDemo.close_ingredients(@world)
    @world.individual(:other, type: :Drink).note = "other"
    old = @world.reason
    @world[:oat_latte].ingredients = [:espresso, :cow_milk]
    s = @world.reason(previous: old)
    assert s.incremental?
    assert_includes s.recomputed_ids, :cow_milk
    assert_includes s.recomputed_ids, :oat_milk
    refute_includes s.recomputed_ids, :other
    assert_same old.evidence(:other, :Drink), s.evidence(:other, :Drink)
    refute_same old[:other], s[:other]
    assert_same s[:cow_milk], s[:oat_latte].ingredients.last
    refute_respond_to s[:oat_latte], :allergy_badge
    assert_respond_to old[:oat_latte], :allergy_badge
    assert_matches_full(@world, s)
    assert_empty @world.reason(previous: s).recomputed_ids
    assert_raises(ArgumentError) { Cafe.new_world.reason(previous: false) }
  end

  def test_repeated_edits_including_removed_edges_closures_and_negative_types
    w = Cafe.new_world
    ids = Array.new(6) { |i| :"milk#{i}" }
    ids.each_with_index do |id, i|
      w.individual(id, type: :Ingredient)
      w.individual(:"d#{i}", type: :Drink).ingredients = [id]
    end
    w.individual(:isolated, type: :Drink)
    s = w.reason
    rng = Random.new(39)
    32.times do
      item = w[ids.sample(random: rng)]
      drink = w[:"d#{rng.rand(ids.size)}"]
      case rng.rand(5)
      when 0 then item.assert_not_type!(:Dairy)
      when 1 then item.retract_not_type!(:Dairy)
      when 2 then drink.close_property!(:ingredients)
      when 3 then drink.open_property!(:ingredients)
      when 4 then drink.ingredients = ids.sample(rng.rand(3), random: rng)
      end
      s = w.reason(previous: s)
      assert s.incremental?
      assert_matches_full(w, s)
    end
  end

  def test_fallback_for_keys_aliases_and_changed_sources
    schema = Onto.define(prefix: "urn:keys:") do
      concept(:User) do
        property :code, type: :string
        has_key :code
      end
    end
    w = schema.new_world
    %i[a b].each { |id| w.individual(id, type: :User).code = id.to_s }
    old = w.reason
    w[:a].code = "b"
    current = w.reason(previous: old)
    refute current.incremental?
    assert current.same_as?(:a, :b)
    s = @world.reason
    @world.assert_same!(:oat_milk, :alias)
    refute @world.reason(previous: s).incremental?
    @world.retract_same!(:oat_milk, :alias)
    @world.source(:menu, name: "Menu")
    refute @world.reason(previous: s).incremental?
    assert_raises(ArgumentError) { w.reason(previous: s) }
  end

  def test_merged_relations_preserve_required_values_and_cross_component_differences
    schema = Onto.define(prefix: "urn:values:") do
      concept(:Item) { property :active, type: :boolean }
      concept(:Active) { equivalent_to has_value(:active, true) }
    end
    w = schema.new_world
    w.individual(:a, type: :Active)
    w.individual(:b)
    old = w.reason
    w.assert_not!(:b, :active, true)
    s = w.reason(previous: old)
    assert_equal [:b], s.recomputed_ids
    assert s.different?(:a, :b)
    assert_equal true, s.property_value(:a, :active)
    assert_matches_full(w, s)
    w[:b].active = true
    assert_raises(Onto::InconsistencyError) { w.reason(previous: s) }
  end

  private

  def assert_matches_full(w, s)
    full = w.reason
    assert full.diff(s).empty?
    full.records.each_key do |id|
      assert_equal full[id].all_types, s[id].all_types
      assert_equal w.schema.concepts.keys.map { |t| full.classification(id, t) },
                   w.schema.concepts.keys.map { |t| s.classification(id, t) }
    end
  end
end
