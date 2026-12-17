# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class TransactionTest < CafeTest
  def test_validation_and_commit_isolate_original_and_draft
    w = ShopDemo.world
    w[:order].pickup = "12:00"
    before = w.reason
    old = w[:order]
    result = w.transaction(validate: ShopDemo::Checkout, strict_methods: true) do |draft|
      draft[:order].pickup = nil
      draft.source(:db, name: "DB")
      draft.assert_different!(:aya, :coffee)
    end
    refute result.committed?
    assert_equal [:pickup], result.violations.map(&:property)
    assert_nil result.input_diff
    assert_nil result.snapshot
    assert_same old, w[:order]
    assert before.diff(w.reason).empty?

    leaked = nil
    result = w.transaction(validate: [ShopDemo::Checkout]) do |draft|
      leaked = draft
      draft.source(:db, name: "DB")
      draft[:order].set!(:pickup, "13:00", source: :db)
      draft.assert_different!(:aya, :coffee)
      draft.assert_same!(:aya, :alias)
    end
    assert result.committed?
    assert_nil result.input_diff
    assert_empty result.violations
    leaked[:order].pickup = "14:00"
    old.pickup = "11:00"
    assert_equal "12:00", before[:order].pickup
    assert_equal "13:00", w[:order].pickup
    assert result.snapshot.diff(w.reason).empty?
    assert_equal [:db], w.reason.value_evidence(:order, :pickup, "13:00").sources
    assert w.reason.different?(:aya, :coffee)
    assert w.reason.same_as?(:aya, :alias)
    refute w[:order].asserted_types.include?(:Reward)
  end

  def test_reasoning_failure_and_repair_of_inconsistent_world
    w = Cafe.new_world
    w.individual(:x, type: :Plant)
    failed = w.transaction { |d| d[:x].assert_type!(:Dairy) }
    refute failed.committed?
    assert_kind_of Onto::InconsistencyError, failed.error
    refute_empty failed.conflicts
    assert_equal :refuted, w.reason.classify(:x, :Dairy)
    w[:x].assert_type!(:Dairy)
    assert w.transaction { |d| d[:x].retract_type!(:Dairy) }.committed?
  end

  def test_strict_method_and_projection_failures
    schema = Onto.define(prefix: "urn:transaction:") do
      concept(:A) do
        property :peer, symmetric: true, multiple: false
        def badge = :a
      end
      concept(:B) { def badge = :b }
    end
    w = schema.new_world
    w.individual(:a, type: :A)
    result = w.transaction(strict_methods: true) { |d| d[:a].assert_type!(:B) }
    refute result.committed?
    assert_equal %i[A B], result.method_conflicts[:a][:badge].sort
    result = w.transaction do |d|
      d.individual(:b).peer = :a
      d.individual(:c).peer = :a
    end
    refute result.committed?
    assert_kind_of Onto::ProjectionError, result.error
    assert_equal [:a], w.reason.records.keys
    assert w.transaction { |d| d[:a].assert_type!(:B) }.committed?
  end

  def test_changes_to_original_during_edit_are_not_lost
    w = ShopDemo.world
    result = w.transaction do |draft|
      draft[:order].pickup = "11:00"
      w[:coffee].price = 650
    end
    assert result.stale?
    refute result.committed?
    assert_equal [:coffee], result.input_diff.changed_ids
    assert_equal [500, 650], result.input_diff[:coffee].changed_properties[:price]
    assert_same result.input_diff, result.error.input_diff
    assert_nil w[:order].pickup
    assert_equal 650, w[:coffee].price
    assert w.transaction { |draft| draft[:order].pickup = "11:30" }.committed?
  end

  def test_errors_in_block_propagate_and_release_guard
    w = ShopDemo.world
    assert_raises(ArgumentError) { w.transaction }
    assert_raises(ArgumentError) { w.transaction(validate: Onto.profile(Cafe) {}) { flunk } }
    assert_raises(ArgumentError) { w.transaction(strict_methods: 1) { flunk } }
    assert_raises(ArgumentError) { w.transaction { w.transaction { flunk } } }
    assert_raises(Onto::ProjectionError) do
      w.transaction do |draft|
        draft[:order].pickup = "14:00"
        raise Onto::ProjectionError, "from block"
      end
    end
    assert_nil w[:order].pickup
    assert w.transaction { |draft| draft[:order].pickup = "15:00" }.committed?
  end
end
