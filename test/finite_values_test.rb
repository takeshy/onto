# frozen_string_literal: true

require_relative "test_helper"

class FiniteValuesTest < Minitest::Test
  Orders = Onto.define(prefix: "urn:finite:") do
    concept(:Order) do
      property :paid, type: :boolean
      property :price, type: :integer
      property :note, type: :string
    end
    concept(:PaidKnown) { sub_class_of data_exact_cardinality(:paid, 1) }
    concept(:Both) { sub_class_of data_min_cardinality(:paid, 2) }
    concept(:Paid) do
      equivalent_to has_value(:paid, true)
      def receipt = :issued
    end
    concept(:TwoPrices) { sub_class_of data_min_cardinality(:price, 2) }
    concept(:Prices) { sub_class_of data_all_values_from(:price, gt: 498, lt: 502) }
    concept(:Has500) { equivalent_to has_value(:price, 500) }
    concept(:Offer) { sub_class_of data_some_values_from(:price, gte: 499, lte: 500) }
    concept(:EmptyNote) { sub_class_of data_some_values_from(:note, length: 0) }
  end

  def test_exhausted_boolean_requires_existence_to_conflict
    w = Orders.new_world
    o = w.individual(:order)
    [true, false].each { |v| o.assert_not!(:paid, v) }
    assert_equal :refuted, w.reason.classify(:order, :PaidKnown)
    o.assert_type!(:PaidKnown)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    conflict = error.conflicts.find { |c| c.to_text.include?("false") && c.to_text.include?("true") }
    assert_includes conflict.to_mermaid, "paid"
  end

  def test_multiple_required_values_are_inferred_together_without_input
    w = Orders.new_world
    w.individual(:order, type: %i[Both Prices TwoPrices]).assert_not!(:price, 501)
    snapshot = w.reason
    assert_equal [false, true], snapshot.property_value(:order, :paid)
    assert_equal [499, 500], snapshot.property_value(:order, :price)
    assert_equal :issued, snapshot[:order].receipt
    assert_equal :entailed, snapshot.classify_value(:order, :price, 500)
    assert_empty snapshot.records[:order].props
  end

  def test_only_excluded_values_inside_the_intersection_reduce_capacity
    w = Orders.new_world
    o = w.individual(:order, type: %i[TwoPrices Prices])
    [498, 501, 501, 502].each { |n| o.assert_not!(:price, n) }
    w.reason
    o.assert_not!(:price, 499)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_exhausted_existential_interval_is_a_counterexample_even_without_a_universal
    w = Orders.new_world
    o = w.individual(:order)
    [499, 500].each { |n| o.assert_not!(:price, n) }
    assert_equal :refuted, w.reason.classify(:order, :Offer)
    o.assert_type!(:Offer)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_only_remaining_boolean_enables_behavior_until_denial_is_retracted
    w = Orders.new_world
    w.source(:invoice, name: "Invoice")
    w.source(:audit, name: "Audit")
    o = w.individual(:order, type: :Order)
    o.assert_not!(:paid, false, source: :audit)
    assert_equal :unknown, w.reason.classify_value(:order, :paid, true)
    o.assert_type!(:PaidKnown, source: :invoice)
    before = w.reason
    assert_equal :entailed, before.classify_value(:order, :paid, true)
    assert_equal :issued, before[:order].receipt
    assert_equal %i[audit invoice], before.method_evidence(:order, :receipt).sources.sort
    refute_includes before.facts_to_turtle, ":order :paid true"
    o.retract_not!(:paid, false)
    after = w.reason(previous: before)
    assert_equal :unknown, after.classify(:order, :Paid)
    refute_respond_to after[:order], :receipt
    assert_equal true, before[:order].paid
    o.assert_not!(:paid, true)
    assert_equal false, w.reason[:order].paid
  end

  def test_remaining_prices_complete_a_partial_list_and_preserve_the_original
    w = Orders.new_world
    o = w.individual(:order, type: %i[Prices TwoPrices])
    o.price = [499]
    assert_equal :unknown, w.reason.classify(:order, :Has500)
    o.assert_not!(:price, 501)
    before = w.reason
    assert_equal [499, 500], before.property_value(:order, :price)
    assert_equal :entailed, before.classify(:order, :Has500)
    assert_includes before.explain(:order, :Has500), "501"
    assert_equal [499], o.price
    refute_includes before.facts_to_turtle, ":order :price 500"
    o.retract_not!(:price, 501)
    assert_equal [499], w.reason(previous: before).property_value(:order, :price)
    assert_predicate before.property_value(:order, :price), :frozen?
  end

  def test_existential_and_alias_denials_do_not_constrain_other_values
    w = Orders.new_world
    w.individual(:order, type: %i[Offer EmptyNote]).price = [700]
    w.individual(:alias).assert_not!(:price, 499)
    w.assert_same!(:order, :alias)
    snapshot = w.reason
    assert_equal [700, 500], snapshot.property_value(:order, :price)
    assert_equal "", snapshot.property_value(:order, :note)
    assert_equal :unknown, snapshot.classify_value(:order, :price, 501)
  end

  def test_upper_cardinality_is_not_the_size_of_the_domain
    schema = Onto.define(prefix: "urn:wide:") do
      concept(:Item) do
        property :n, type: :integer, functional: true
        sub_class_of data_exact_cardinality(:n, 1)
        sub_class_of data_all_values_from(:n, gte: 0, lte: 10**20)
      end
    end
    w = schema.new_world
    w.individual(:item, type: :Item).assert_not!(:n, 0)
    assert_nil w.reason.property_value(:item, :n)
  end
end
