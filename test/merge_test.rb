# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"
require "tmpdir"

class MergeTest < CafeTest
  def setup
    @base = ShopDemo.world
    @local = @base.dup
    @remote = @base.dup
  end

  def merge(**options) = @base.merge(@local, @remote, **options)

  def test_independent_edits_are_previewed_relative_to_local_and_reversible
    @local[:coffee].price = 650
    @local[:order].code = "A13"
    @remote[:order].pickup = "12:30"
    result = merge(validate: ShopDemo::Checkout)
    assert result.success?, result.explain
    assert_empty result.conflicts
    assert_equal [:order], result.changes.changed_ids
    assert_equal 650, result.preview.before[:coffee].price
    assert_equal "A13", result.preview.after[:order].code
    assert_equal "12:30", result.preview.after[:order].pickup
    refute result.preview.diff.empty?
    assert_nil @local[:order].pickup
    assert_equal 500, @remote[:coffee].price
    assert_nil @base[:order].pickup

    Dir.mktmpdir do |dir|
      path = File.join(dir, "merged.json")
      result.changes.save(path, compact: true)
      loaded = @base.schema.load_fact_diff(path, base: @local)
      assert result.apply_to(@local).committed?
      assert_equal "12:30", @local[:order].pickup
      assert result.apply_to(@local).stale?
      assert loaded.reverse.apply_to(@local).committed?
      assert_nil @local[:order].pickup
      assert_equal 650, @local[:coffee].price
    end
  end

  def test_coalesces_identical_edits_and_rejects_changed_target
    @local[:coffee].price = @remote[:coffee].price = 700
    assert merge.changes.empty?
    @remote[:order].pickup = "12:30"
    result = merge
    @local[:coffee].price = 750
    assert result.apply_to(@local).stale?
    assert_nil @local[:order].pickup
    assert_equal 700, result.preview.after[:coffee].price
  end

  def test_conflict_includes_three_values_and_does_not_partially_apply
    @local[:coffee].price = 600
    @remote[:coffee].price = 700
    @remote[:order].pickup = "12:30"
    result = merge
    refute result.success?
    assert_nil result.changes
    assert_nil result.preview
    conflict = result.conflicts.fetch(0)
    assert_equal :value, conflict.kind
    assert_equal %w[value coffee price], conflict.path
    assert_equal [500, 600, 700], [conflict.base, conflict.local, conflict.remote]
    assert_includes result.explain, "price"
    assert_raises(ArgumentError) { result.apply_to(@local) }
    assert_nil @local[:order].pickup
  end

  def test_unset_differs_from_nil_and_arrays_are_atomic
    @local[:order].pickup = nil
    @remote[:order].pickup = "12:30"
    @local[:order].items = [:coffee, :coffee]
    @remote[:order].items = []
    conflicts = merge.conflicts.to_h { |c| [c.path.last, c] }
    assert_same Onto::FactDiff::UNSET, conflicts["pickup"].base
    assert_nil conflicts["pickup"].local
    assert_equal %w[coffee coffee], conflicts["items"].local
    assert conflicts["items"].local.first.frozen?
  end

  def test_closure_cannot_be_transferred_to_a_different_list
    @local[:order].close_property!(:items)
    @remote[:order].items = []
    assert_equal [:closure], merge.conflicts.map(&:kind)
    assert_equal [:closure], @base.merge(@remote, @local).conflicts.map(&:kind)
    @remote[:order].items = [:coffee]
    @remote[:order].pickup = "12:30"
    assert merge.preview.after.to_world[:order].closed?(:items)
  end

  def test_independent_additions_keep_order_and_sources
    @local.individual(:latte, type: :Coffee)
    @remote.individual(:tea, type: :Product)
    @remote.source(:catalog, name: "Catalog")
    @remote[:coffee].set!(:price, 610, source: :catalog)
    result = merge
    assert result.success?, result.explain
    assert_equal %i[coffee aya order latte tea], result.preview.after.records.keys
    assert result.apply_to(@local).committed?
    assert_equal @remote[:coffee].fact_sources, @local[:coffee].fact_sources
    assert_equal @remote.sources, @local.sources
  end

  def test_concurrent_addition_and_deletion_vs_edit
    @local.individual(:tea, type: :Product)
    @remote.individual(:tea, type: :Coffee)
    assert_equal [:concurrent_add], merge.conflicts.map(&:kind)
    @remote = @base.schema.new_world
    @local[:coffee].price = 700
    assert_equal [:delete_edit], merge.conflicts.map(&:kind)
    @local[:coffee].price = 500
    assert_equal [:tea], merge.preview.after.records.keys
  end

  def test_combined_types_may_contradict_each_other
    base = Cafe.new_world
    base.individual(:x, type: :Ingredient)
    a, b = base.dup, base.dup
    a[:x].assert_type!(:Dairy)
    b[:x].assert_type!(:Plant)
    a.reason
    b.reason
    result = base.merge(a, b)
    refute result.success?
    refute result.preview.success?
    assert_nil result.changes
    assert_equal :logical, result.conflicts.first.kind
    assert_equal result.preview.conflicts.first.evidence, result.conflicts.first.evidence
    refute_nil result.conflicts.first.evidence
  end

  def test_local_inconsistency_can_be_resolved
    @base.assert_not_type!(:aya, :Member)
    @local = @base.dup
    @local[:coffee].price = 700
    result = merge
    assert result.success?, result.explain
    assert_nil result.preview.before
    assert_nil result.preview.diff
    assert_equal 10, result.preview.after[:order].points
    assert result.apply_to(@local).committed?
  end

  def test_validation_is_separate_from_reasoning_and_rechecked_on_apply
    reward = Onto.contract(@base.schema) { responds_to :order, :points }
    @remote[:order].items = []
    result = merge(validate: ShopDemo::Checkout, ensure_contract: reward)
    assert result.preview.success?
    assert_nil result.changes
    assert_equal [:validation], result.conflicts.map(&:kind).uniq
    assert_includes result.violations.map(&:rule), :responds_to
    assert_includes result.violations.map(&:rule), :min_count
    refute merge.apply_to(@local, ensure_contract: reward).committed?
    assert_equal [:coffee], @local[:order].items
  end

  def test_projection_and_strict_method_conflicts
    schema = Onto.define(prefix: "urn:merge:") do
      concept(:A) do
        property :peer, symmetric: true, multiple: false
        def badge = :a
      end
      concept(:B) { def badge = :b }
    end
    base = schema.new_world
    base.individual(:x)
    a, b = base.dup, base.dup
    a[:x].assert_type!(:A)
    b[:x].assert_type!(:B)
    assert base.merge(a, b).success?
    result = base.merge(a, b, strict_methods: true)
    assert_equal [:method], result.conflicts.map(&:kind)
    assert_equal %i[A B], result.method_conflicts[:x][:badge].sort
    a.individual(:y).peer = :x
    b.individual(:z).peer = :x
    assert_equal [:projection], base.merge(a, b).conflicts.map(&:kind)
  end

  def test_argument_guards
    assert_raises(ArgumentError) { @base.merge(@local, Cafe.new_world) }
    assert_raises(ArgumentError) { merge(strict_methods: 1) }
    assert_raises(ArgumentError) { merge.apply_to(@local) { flunk } }
  end
end
