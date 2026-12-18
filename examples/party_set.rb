# frozen_string_literal: true

require "onto"

module PartySetDemo
  Menu = Onto.define(prefix: "https://example.org/party#") do
    concept :Order do
      property :items, multiple: true
      property :extras, sub_property_of: :items, multiple: true
      property :buyer, functional: true, inverse_of: :orders
      property :orders
    end
    concept(:Drink) { disjoint_with :Cake }
    concept(:Cake)
    concept(:NeedsExtra) { sub_class_of min_cardinality(:extras, 1) }
    concept(:NeedsTwo) { sub_class_of min_cardinality(:extras, 2) }
    concept(:NeedsDrinks) { sub_class_of min_cardinality(:items, 2, is_a: :Drink) }
    concept(:NeedsCake) { sub_class_of some_values_from(:items, is_a: :Cake) }
    concept(:Small) { sub_class_of max_cardinality(:items, 2) }
    concept :PartySet do
      sub_class_of :NeedsDrinks
      sub_class_of :NeedsCake
    end
    concept :LargeOrder do
      equivalent_to min_cardinality(:items, 3)
      def shipping = :free
    end
    concept(:BoughtOrder) { equivalent_to has_value(:orders, :order) }
  end
end

if $PROGRAM_NAME == __FILE__
  w = PartySetDemo::Menu.new_world
  w.individual(:aya)
  w.individual(:bob)
  w.assert_different!(:aya, :bob)
  order = w.individual(:order, type: %i[Order NeedsExtra])
  order.items = %i[coffee cake]
  order.close_property!(:items)
  order.assert_not!(:extras, :coffee)
  order.buyer = :aya
  w.individual(:party, type: :PartySet)
  snapshot = w.reason
  p snapshot.property_value(:order, :extras)
  p snapshot.classify_value(:bob, :orders, :order)
  p snapshot[:party].shipping
  puts snapshot.explain(:party, :LargeOrder)
end
