# frozen_string_literal: true

require "onto"

module ForcedValuesDemo
  Orders = Onto.define(prefix: "https://example.org/forced#") do
    concept :Order do
      property :buyer, functional: true
      property :main_buyer, sub_property_of: :buyer
      property :paid, type: :boolean
      property :price, type: :integer, multiple: true
    end
    concept(:Member)
    concept(:Main) { sub_class_of some_values_from(:main_buyer, is_a: :Member) }
    concept(:PaidKnown) { sub_class_of data_exact_cardinality(:paid, 1) }
    concept :TwoPrices do
      sub_class_of data_min_cardinality(:price, 2)
      sub_class_of data_all_values_from(:price, gte: 499, lte: 501)
    end
    concept(:AyaMain) { equivalent_to has_value(:main_buyer, :aya) }
    concept(:BobBuyer) { equivalent_to has_value(:buyer, :bob) }
    concept(:Has500) { equivalent_to has_value(:price, 500) }
    concept :Paid do
      equivalent_to has_value(:paid, true)
      def receipt = "支払い済み"
    end
  end

  def self.world
    w = Orders.new_world
    w.individual(:aya)
    w.individual(:bob)
    w.assert_different!(:aya, :bob)
    order = w.individual(:order, type: %i[Order Main PaidKnown TwoPrices])
    order.buyer = :aya
    order.assert_not!(:paid, false)
    order.assert_not!(:price, 501)
    w
  end
end

if $PROGRAM_NAME == __FILE__
  world = ForcedValuesDemo.world
  before = world.reason
  puts before[:order].receipt
  p before[:order].price
  p before[:order].main_buyer.id
  p before.classify_value(:order, :buyer, :bob)
  puts before.explain(:order, :Has500)
  world.retract_not!(:order, :paid, false)
  after = world.reason(previous: before)
  p after.classify_value(:order, :paid, true)
  p after[:order].respond_to?(:receipt)
end
