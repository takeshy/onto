# frozen_string_literal: true

require_relative "test_helper"

class SnapshotTest < CafeTest
  def test_conflicting_methods_are_independent_of_definition_and_assertion_order
    [%i[Alpha Zeta], %i[Zeta Alpha]].each do |names|
      schema = Onto.define(prefix: "https://example.org/order#") do
        names.each { |name| concept(name) { define_method(:label) { name } } }
      end
      world = schema.new_world
      world.individual(:first, type: names)
      second = world.individual(:second, type: names.reverse)
      before = world.reason

      assert_equal :Alpha, before[:first].label
      assert_equal :Alpha, before[:second].label
      assert_kind_of schema::Alpha, before[:second]
      assert_kind_of schema::Zeta, before[:second]

      second.retract_type!(:Alpha)
      after = world.reason
      assert_equal :Zeta, after[:second].label
      assert_equal :Alpha, before[:second].label
    end
  end

  def test_inferred_method_priority_is_independent_of_discovery_order
    schema = Onto.define(prefix: "https://example.org/inferred-order#") do
      concept :Item do
        property :left
        property :right
      end
      concept :Forbidden
      concept :Alpha do
        equivalent_to all_values_from(:left, not_a: :Forbidden)
        def label = :alpha
      end
      concept :Zeta do
        equivalent_to all_values_from(:right, not_a: :Forbidden)
        def label = :zeta
      end
    end
    world = schema.new_world
    item = world.individual(:item, type: :Item)
    item.close_property!(:left)
    item.close_property!(:right)

    before = world.reason[:item]
    assert_equal :alpha, before.label
    item.open_property!(:left)
    assert_equal :zeta, world.reason[:item].label
    assert_equal :alpha, before.label
  end

  def test_composition_keeps_ruby_parent_lookup_and_extension_hooks
    hooks = []
    schema = Onto.define(prefix: "https://example.org/parents#") do
      concept :Child do
        sub_class_of :Zeta
        sub_class_of :Alpha
        define_singleton_method(:extended) { |_| hooks << :child }
        def label = [:child, super]
      end
      concept :Zeta do
        define_singleton_method(:extended) { |_| hooks << :zeta }
        def label = :zeta
      end
      concept :Alpha do
        define_singleton_method(:extended) { |_| hooks << :alpha }
        def label = :alpha
      end
    end
    world = schema.new_world
    world.individual(:item, type: [:Zeta, :Child])

    projected = world.reason[:item]
    assert_equal [:child, :alpha], projected.label
    assert_kind_of schema::Alpha, projected
    assert_kind_of schema::Zeta, projected
    assert_equal %i[alpha child zeta], hooks.sort
  end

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
    assert_equal %i[Blend ContainsCoffee Drink], after[:oat_latte].all_types.sort
    assert_equal "コーヒー入り", after[:oat_latte].coffee_badge
    assert_equal "材料2種以上", after[:oat_latte].blend_badge
    assert after.different?(:espresso, :cow_milk)
    refute_includes after.closure_to_turtle, ":cow_milk owl:differentFrom :espresso"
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
