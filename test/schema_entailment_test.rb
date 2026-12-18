# frozen_string_literal: true

require_relative "test_helper"

class SchemaEntailmentTest < Minitest::Test
  Menu = Onto.define(prefix: "urn:orders:") do
    concept(:Order) { property :items, multiple: true }
    concept(:DiscountOrder) do
      equivalent_to some_values_from(:items, is_a: :Cheap)
      def discount = 50
    end
    concept(:LunchOrder) do
      sub_class_of :Order
      sub_class_of some_values_from(:items, is_a: :LunchOffer)
    end
    concept(:Cheap) do
      property :price, type: :integer
      equivalent_to data_some_values_from(:price, lt: 500)
    end
    concept(:LunchOffer) { equivalent_to data_some_values_from(:price, gte: 300, lt: 500) }
    concept(:Voucher) do
      property :order
      equivalent_to some_values_from(:order, is_a: :DiscountOrder)
    end
  end

  def test_subsumption_without_a_named_item_propagates_with_sources_and_can_be_retracted
    w = Menu.new_world
    w.source(:menu, name: "Menu")
    w.individual(:other)
    w.individual(:order).assert_type!(:LunchOrder, source: :menu)
    w.individual(:voucher).order = :order
    assert_equal :entailed, Menu.subsumption(:LunchOrder, :DiscountOrder)
    before = w.reason
    assert_equal :entailed, before.classify(:order, :DiscountOrder)
    assert_equal 50, before[:order].discount
    assert_nil before[:order].items
    assert_equal :entailed, before.classify(:voucher, :Voucher)
    assert_equal [:menu], before.method_evidence(:order, :discount).sources
    assert_includes before.explain(:order, :DiscountOrder), ":LunchOrder"
    assert_includes before.to_mermaid(:order, :DiscountOrder), ":LunchOrder"
    refute_includes before.facts_to_turtle, ":order a :DiscountOrder"
    w[:order].retract_type!(:LunchOrder)
    after = w.reason(previous: before)
    assert after.incremental?
    assert_equal :unknown, after.classify(:voucher, :Voucher)
    refute_respond_to after[:order], :discount
    assert_equal 50, before[:order].discount
    assert_empty after.diff(w.reason).changed_ids
  end
end
