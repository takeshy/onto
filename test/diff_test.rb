# frozen_string_literal: true

require_relative "test_helper"

class DiffTest < CafeTest
  def test_milk_replacement_reports_the_lost_method_and_counterexample
    CafeDemo.close_ingredients(@world)
    before = @world.reason
    @world[:oat_latte].ingredients = [:espresso, :cow_milk]
    after = @world.reason
    diff = before.diff(after)
    assert_equal [:oat_latte], diff.changed_ids
    change = diff[:oat_latte]
    assert_equal :changed, change.status
    assert_equal [%i[espresso oat_milk], %i[espresso cow_milk]], change.changed_properties[:ingredients]
    assert_equal [:DairyFree], change.removed_types
    assert_equal %i[Blend ContainsCoffee Drink], change.retained_types.sort
    assert_equal [:allergy_badge], change.removed_methods
    assert_equal [:allergy_badge], after.diff(before)[:oat_latte].added_methods
    assert_empty change.changed_method_owners
    assert_includes diff.explain, "反例: :cow_milk"
    assert_includes diff.explain, "allergy_badge"
    assert_raises(FrozenError) { change.changed_properties[:ingredients].clear }
    assert_equal :unchanged, diff[:oats].status
    assert after.diff(@world.reason).empty?
  end

  def test_replacing_a_method_owner_is_not_a_method_removal
    schema = Onto.define(prefix: "https://example.org/owners#") do
      concept :Alpha do
        def label = :alpha
      end
      concept :Zeta do
        def label = :zeta
      end
    end
    world = schema.new_world
    item = world.individual(:item, type: %i[Alpha Zeta])
    before = world.reason
    item.retract_type!(:Alpha)
    after = world.reason
    change = before.diff(after)[:item]
    assert_equal({ label: %i[Alpha Zeta] }, change.changed_method_owners)
    assert_empty change.removed_methods
    assert_empty change.added_methods
    assert_includes before.explain_method(:item, :label), ":Alpha"
    assert_includes after.explain_method(:item, :label), ":Zeta"
  end

  def test_edits_without_type_changes_and_new_or_missing_records
    before = @world.reason
    @world[:oat_latte].close_property!(:ingredients)
    @world[:espresso].assert_type!(:Ingredient)
    @world.individual(:extra, type: [])
    after = @world.reason
    diff = before.diff(after)
    assert_equal [:ingredients], diff[:oat_latte].closed_properties
    assert_equal [:ingredients], after.diff(before)[:oat_latte].opened_properties
    assert_equal [:Ingredient], diff[:espresso].added_assertions
    assert_empty diff[:espresso].added_types
    assert_equal :added, diff[:extra].status
    assert_equal :removed, after.diff(before)[:extra].status
    assert_includes after.diff(before).explain, ":extra"
    assert_raises(ArgumentError) { before.diff(Onto.define(prefix: "https://example.org/other#") {}.new_world.reason) }
  end

  def test_difference_assertions_and_indirect_effects
    before = @world.reason
    @world.retract_different!(:espresso, :oat_milk)
    after = @world.reason
    diff = before.diff(after)
    assert_includes diff.removed_different_pairs, %i[espresso oat_milk]
    assert_equal [:blend_badge], diff[:oat_latte].removed_methods
    @world.assert_different!(:x, :y)
    only_pair = after.diff(@world.reason)
    refute only_pair.empty?
    assert_empty only_pair.changed_ids
    assert_includes only_pair.added_different_pairs, %i[x y]
  end

  def test_indirect_change_can_remove_a_method_without_editing_the_drink
    CafeDemo.close_ingredients(@world)
    before = @world.reason
    @world[:oat_milk].open_property!(:made_from)
    diff = before.diff(@world.reason)
    assert_equal %i[oat_latte oat_milk], diff.changed_ids.sort
    assert_empty diff[:oat_latte].changed_properties
    assert_equal [:allergy_badge], diff[:oat_latte].removed_methods
    assert_equal [:NonDairyIngredient], diff[:oat_milk].removed_types
    assert_includes diff.explain, ":made_from が未閉鎖"
  end
end
