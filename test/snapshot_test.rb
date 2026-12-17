# frozen_string_literal: true

require_relative "test_helper"

class SnapshotTest < CafeTest
  def test_concept_methods_cannot_intercept_extension_or_freezing_during_projection
    schema = Onto.define(prefix: "https://example.org/projection#") do
      concept :Overrides do
        def extend(*) = raise("projection called the concept's extend")
        def freeze = self
      end
      concept :Other do
        def label = "other"
      end
    end
    world = schema.new_world
    world.individual(:item, type: %i[Overrides Other])

    projected = world.reason[:item]
    assert_kind_of schema::Overrides, projected
    assert_kind_of schema::Other, projected
    assert_equal "other", projected.label
    assert_predicate projected, :frozen?
    assert_raises(FrozenError) { projected.instance_variable_set(:@id, :changed) }
  end

  def test_reprojection_removes_methods_and_resolves_references_in_each_snapshot
    CafeDemo.close_ingredients(@world)
    before = @world.reason
    @world[:oat_latte].ingredients = [before[:espresso], @world[:cow_milk]]
    after = @world.reason
    assert_equal [:espresso, :cow_milk], @world[:oat_latte].ingredients
    assert_same before[:oat_milk], before[:oat_latte].ingredients.last
    assert_same after[:cow_milk], after[:oat_latte].ingredients.last
    assert_same after[:espresso], after[:oat_latte].ingredients.first
    refute_same before[:espresso], after[:espresso]
    assert before[:oat_latte].respond_to?(:allergy_badge)
    refute after[:oat_latte].respond_to?(:allergy_badge)
    refute_kind_of Cafe::DairyFree, after[:oat_latte]
    assert_equal [:Drink], after[:oat_latte].all_types
    assert_equal "oat_latte (¥850)", after[:oat_latte].label
  end

  def test_mutable_inputs_and_world_updates_cannot_change_the_snapshot
    text = +"アイス"
    ids = [:oats]
    @world[:oat_latte].note = text
    @world[:oat_latte].ingredients = ids
    snap = @world.reason
    text.replace("ホット")
    ids.clear
    @world[:oat_latte].note = "変更"
    @world[:oat_latte].close_property!(:ingredients)
    assert_equal "アイス", snap[:oat_latte].note
    assert_equal [snap[:oats]], snap[:oat_latte].ingredients
    refute snap.records[:oat_latte].closed?(:ingredients)
  end

  def test_public_handles_cannot_desynchronize_membership_and_methods
    CafeDemo.close_ingredients(@world)
    snap = @world.reason
    latte = snap[:oat_latte]
    assert_raises(FrozenError) { snap.types_map[:oat_latte].delete(:DairyFree) }
    assert_raises(FrozenError) { snap.records.clear }
    assert_raises(FrozenError) { snap.individuals.clear }
    assert_raises(FrozenError) { snap.records[:oat_latte].retract_type!(:Drink) }
    assert_raises(FrozenError) { latte.ingredients.clear }
    assert_raises(FrozenError) { latte.note.replace("変更") }
    assert_raises(FrozenError) { latte.all_types.clear }
    assert_raises(FrozenError) { latte.extend(Module.new) }
    assert_raises(FrozenError) { Cafe::Drink.define_method(:extra) {} }
    assert snap.instance_of?(:oat_latte, :DairyFree)
    assert_kind_of Cafe::DairyFree, latte
  end
end
