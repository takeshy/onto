# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class MergeResolutionTest < CafeTest
  def setup
    @base = ShopDemo.world
    @a, @b = @base.dup, @base.dup
    @a[:coffee].price = 600
    @b[:coffee].price = 700
  end

  def merge(**options) = @base.merge(@a, @b, **options)

  def test_partial_choices_are_immutable_and_carry_forward
    @a[:order].pickup = "12:00"
    @b[:order].pickup = "13:00"
    @b[:order].code = "B1"
    original = merge
    partial = original.resolve { |c| :local if c.path == %w[value coffee price] }
    assert_equal 2, original.conflicts.size
    assert_equal [%w[value order pickup]], partial.conflicts.map(&:path)
    assert_nil partial.changes
    assert_same partial, partial.resolve { nil }
    assert_raises(ArgumentError) { partial.apply_to(@a) }
    result = partial.resolve { :remote }
    assert result.success?, result.explain
    assert result.frozen?
    assert_nil original.preview
    assert_equal "12:00", @a[:order].pickup
    assert result.apply_to(@a).committed?
    assert_equal [600, "13:00", "B1"], [@a[:coffee].price, @a[:order].pickup, @a[:order].code]
    assert result.changes.reverse.apply_to(@a).committed?
    assert_equal "12:00", @a[:order].pickup
  end

  def test_saved_inputs_stale_target_and_invalid_choices
    original = merge
    @a[:coffee].price = 800
    @b[:coffee].price = 900
    @base[:coffee].price = 400
    result = original.resolve { :remote }
    assert_equal 700, result.preview.after[:coffee].price
    assert result.apply_to(@a).stale?
    assert_equal 500, original.resolve { :base }.preview.after[:coffee].price
    assert_raises(ArgumentError) { original.resolve }
    assert_raises(ArgumentError) { original.resolve { :latest } }
  end

  def test_choosing_closure_copies_the_list_and_citations_together
    @a.source(:menu, name: "Menu")
    @a[:order].close_property!(:items, source: :menu)
    @b.source(:supplier, name: "Supplier")
    @b[:order].set!(:items, [:tea], source: :supplier)
    original = merge
    assert_equal %i[closure value], original.conflicts.map(&:kind).sort
    [[:local, @a], [:remote, @b], [:base, @base]].each do |side, world|
      result = original.resolve { side }
      assert result.success?, result.explain
      assert Onto::Record.same_facts?(world[:order], result.preview.after.to_world[:order])
    end
  end

  def test_cited_value_and_absence
    @a.source(:a, name: "A")
    @b.source(:b, name: "B")
    @a[:coffee].set!(:price, 600, source: :a)
    @b[:coffee].set!(:price, 700, source: :b)
    @a[:order].pickup = nil
    @b[:order].pickup = "12:00"
    result = merge.resolve { |c| c.path.last == "pickup" ? :base : :remote }
    assert result.success?, result.explain
    w = result.preview.after.to_world
    assert_equal @b[:coffee].fact_sources, w[:coffee].fact_sources
    refute w[:order].props.key?(:pickup)
  end

  def test_record_and_item_conflicts_can_be_resolved_in_stages
    @a.individual(:tea, type: :Product).price = 300
    @b.individual(:tea, type: :Coffee).price = 500
    original = merge
    assert_equal [:concurrent_add], original.conflicts.map(&:kind)
    result = original.resolve { :local }.resolve { :remote }
    assert_equal 300, result.preview.after[:tea].price
    assert_equal 700, result.preview.after[:coffee].price
    refute original.resolve { :base }.resolve { :local }.preview.after.records.key?(:tea)
    @a = @base.schema.new_world
    @b = @base.dup
    @b[:coffee].price = 850
    assert_equal [:coffee], merge.resolve { :remote }.preview.after.records.keys
    assert_empty merge.resolve { :local }.preview.after.records
  end

  def test_rechecks_contract_profile_and_logic_without_bypass
    c = Onto.contract(@base.schema) { entails_value :coffee, :price, 600 }
    original = merge(ensure_contract: c, validate: ShopDemo::Checkout)
    result = original.resolve { :remote }
    assert_equal %i[required_if entails_value], result.violations.map(&:rule)
    assert_same result, result.resolve { flunk }
    assert_nil result.changes
    @b.assert_not!(:coffee, :price, 600)
    logical = merge.resolve { :local }
    assert_equal [:logical], logical.conflicts.map(&:kind).uniq
    assert_same logical, logical.resolve { flunk }
    assert_raises(ArgumentError) { logical.apply_to(@a) }
    assert merge.resolve { :remote }.success?
  end

  def test_strict_method_check_after_resolution
    schema = Onto.define(prefix: "urn:resolve:") do
      concept(:A) { def price_label = 1 }
      concept(:B) { def price_label = 2 }
    end
    base = schema.new_world
    a, b = base.dup, base.dup
    a.individual(:x, type: :A)
    b.individual(:x, type: [:A, :B])
    original = base.merge(a, b, strict_methods: true)
    assert_equal [:method], original.resolve { :remote }.conflicts.map(&:kind)
    assert original.resolve { :local }.success?
  end
end
