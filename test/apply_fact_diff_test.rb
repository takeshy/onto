# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class ApplyFactDiffTest < CafeTest
  def test_apply_reverse_and_redo_recompute_methods_without_asserting_types
    CafeDemo.close_ingredients(@world)
    original = @world.reason
    edit = @world.dup
    edit[:oat_latte].ingredients = %i[espresso cow_milk]
    change = @world.fact_diff(edit)
    result = change.apply_to(@world, validate: CafeDemo::MenuProfile, strict_methods: true)
    assert result.committed?
    assert @world.same_facts?(edit)
    refute result.snapshot[:oat_latte].respond_to?(:allergy_badge)
    assert original[:oat_latte].respond_to?(:allergy_badge)
    assert_equal %i[espresso oat_milk], original[:oat_latte].ingredients.map(&:id)

    undo = change.reverse
    assert_equal [%i[espresso cow_milk], %i[espresso oat_milk]], undo[:oat_latte].changed_properties[:ingredients]
    reverted = undo.apply_to(@world, validate: CafeDemo::MenuProfile)
    assert reverted.committed?
    assert original.diff(reverted.snapshot).empty?
    assert_equal original[:oat_latte].allergy_badge, reverted.snapshot[:oat_latte].allergy_badge
    refute @world[:oat_latte].asserted_types.include?(:DairyFree)
    refute result.snapshot[:oat_latte].respond_to?(:allergy_badge)
    assert undo.reverse.apply_to(@world).committed?
    assert result.snapshot.diff(@world.reason).empty?
  end

  def test_round_trip_preserves_registration_order_citations_and_unset_values
    left = Cafe.new_world
    left.individual(:a, type: %i[Plant Ingredient])
    left.individual(:b)
    left.individual(:old)
    left.assert_same!(:alias, :a)
    left.source(:menu, name: "First")
    right = Cafe.new_world
    right.source(:menu, name: "Second")
    right.individual(:b, type: :Drink) do |r|
      r.set!(:ingredients, %i[a a], source: :menu)
      r.close_property!(:ingredients, source: :menu)
      r.note = nil
      r.assert_not!(:price, 500, source: :menu)
    end
    right.individual(:new)
    right.individual(:a, type: %i[Ingredient Plant]).assert_not_type!(:Dairy, source: :menu)
    right.assert_different!(:a, :b)
    change = left.fact_diff(right)
    target = left.dup
    assert target.transaction(changes: change).committed?
    assert target.same_facts?(right)
    assert_equal %i[b new a], target.reason.records.keys
    assert_equal %i[Ingredient Plant], target[:a].asserted_types.to_a
    assert target[:b].props.key?(:note)
    assert_equal [:menu], target.reason.negative_evidence(:b, :price, 500).sources
    assert_raises(KeyError) { target[:old] }
    assert change.reverse.apply_to(target).committed?
    assert target.same_facts?(left)
    refute target[:b].props.key?(:note)
    assert_equal "First", target.sources[:menu][:name]
  end

  def test_frozen_inputs_do_not_follow_subsequent_edits_or_share_editable_records
    a = ShopDemo.world
    b = a.dup
    b.source(:staff, name: "Staff")
    b[:order].set!(:takeout, false, source: :staff)
    first, second = a.dup, a.dup
    change = a.fact_diff(b)
    a[:coffee].price = 999
    b.retract_source!(:staff)
    assert change.apply_to(first).committed?
    first[:order].takeout = true
    first.retract_source!(:staff)
    assert change.apply_to(second).committed?
    assert_equal 500, second[:coffee].price
    assert_equal false, second[:order].takeout
    assert_equal [:staff], second.reason.value_evidence(:order, :takeout, false).sources
    assert_raises(FrozenError) { change.after.records[:order].takeout = true }
    assert_raises(FrozenError) { change.after.sources.clear }
    assert change.reverse.apply_to(second).committed?
    assert second.same_facts?(ShopDemo.world)
  end

  def test_unrelated_edit_repeat_and_stale_reverse_never_overwrite
    shop = ShopDemo.world
    after = shop.dup
    after[:coffee].price = 650
    diff = shop.fact_diff(after)
    shop[:order].pickup = "10:00"
    stale = diff.apply_to(shop)
    assert stale.stale?
    assert_nil stale.snapshot
    assert_equal [Onto::FactDiff::UNSET, "10:00"], stale.input_diff[:order].changed_properties[:pickup]
    assert_equal 500, shop[:coffee].price
    assert diff.apply_to(after).stale?
    after[:coffee].price = 700
    failure = diff.reverse.apply_to(after)
    assert failure.stale?
    assert_equal [650, 700], failure.input_diff[:coffee].changed_properties[:price]
    assert_equal 700, after[:coffee].price
  end

  def test_repair_can_start_with_inconsistent_input_but_cannot_reintroduce_it
    world = Cafe.new_world
    world.individual(:x, type: %i[Plant Dairy])
    corrected = world.dup
    corrected[:x].retract_type!(:Dairy)
    diff = world.fact_diff(corrected)
    assert diff.apply_to(world).committed?
    failure = diff.reverse.apply_to(world)
    refute failure.committed?
    assert_kind_of Onto::InconsistencyError, failure.error
    refute_empty failure.conflicts
    assert world.same_facts?(corrected)
  end

  def test_validation_prevents_undo_and_empty_changes_still_validate
    shop = ShopDemo.world
    valid = shop.dup
    valid[:order].pickup = "10:00"
    change = shop.fact_diff(valid)
    empty = shop.fact_diff(shop)
    refute empty.apply_to(shop, validate: ShopDemo::Checkout).committed?
    assert change.apply_to(shop, validate: ShopDemo::Checkout).committed?
    failure = change.reverse.apply_to(shop, validate: [ShopDemo::Checkout])
    refute failure.committed?
    assert_equal [:pickup], failure.violations.map(&:property)
    assert shop.same_facts?(valid)
  end

  def test_projection_and_method_checks_leave_the_target_untouched
    schema = Onto.define(prefix: "urn:diff:") do
      concept(:A) do
        property :peer, symmetric: true, multiple: false
        def badge = :a
      end
      concept(:B) { def badge = :b }
    end
    target = schema.new_world
    target.individual(:a, type: :A)
    proposed = target.dup
    proposed[:a].assert_type!(:B)
    strict = target.fact_diff(proposed).apply_to(target, strict_methods: true)
    assert_equal %i[A B], strict.method_conflicts[:a][:badge].sort
    assert_equal :a, target.reason[:a].badge
    proposed.individual(:b).peer = :a
    proposed.individual(:c).peer = :a
    failed = target.fact_diff(proposed).apply_to(target)
    assert_kind_of Onto::ProjectionError, failed.error
    assert_equal [:a], target.reason.records.keys
  end

  def test_changes_from_projection_hook_are_detected_before_commit
    hook = nil
    schema = Onto.define(prefix: "urn:hook:") do
      concept(:A) { define_singleton_method(:extended) { |_| hook&.call } }
    end
    w = schema.new_world
    proposed = w.dup
    proposed.individual(:x, type: :A)
    change = w.fact_diff(proposed)
    hook = -> { w.individual(:y) }
    stale = change.apply_to(w)
    assert stale.stale?
    assert_equal [:y], stale.input_diff.changed_ids
    assert_equal [:y], w.reason.records.keys
  end

  def test_argument_checks_and_block_exclusion
    diff = @world.fact_diff(@world)
    assert_raises(ArgumentError) { diff.apply_to(ShopDemo.world) }
    assert_raises(ArgumentError) { diff.apply_to(@world.reason) }
    assert_raises(ArgumentError) { diff.apply_to(@world, validate: ShopDemo::Checkout) }
    assert_raises(ArgumentError) { diff.apply_to(@world, strict_methods: 1) }
    assert_raises(ArgumentError) { diff.apply_to(@world) { flunk } }
    assert_raises(ArgumentError) { @world.transaction(changes: false) }
    assert_raises(ArgumentError) { @world.transaction(changes: diff) { flunk } }
    assert_raises(ArgumentError) { @world.transaction { diff.apply_to(@world) } }
    assert diff.apply_to(@world).committed?
  end
end
