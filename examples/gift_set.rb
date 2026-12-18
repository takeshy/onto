# frozen_string_literal: true

require "onto"

module GiftSetDemo
  Shop = Onto.define(prefix: "https://example.org/gift-set#") do
    concept :Order do
      property :items, multiple: true, domain: :Order
      property :paid_items, sub_property_of: :items, disjoint_with: :gifts, multiple: true
      property :specials, sub_property_of: :paid_items, multiple: true
      property :gifts, sub_property_of: :items, multiple: true
      property :featured, sub_property_of: :items
      property :drinks, sub_property_of: :items, range: :Drink
    end
    concept :Drink do
      disjoint_with :Cake
      def serve = :pour
    end
    concept(:Cake)
    concept(:TwoPaid) { sub_class_of min_cardinality(:paid_items, 2) }
    concept(:TwoSpecials) { sub_class_of min_cardinality(:specials, 2) }
    concept(:OneGift) { sub_class_of min_cardinality(:gifts, 1) }
    concept(:OneFeatured) { sub_class_of min_cardinality(:featured, 1) }
    concept(:MaxTwo) { sub_class_of max_cardinality(:items, 2) }
    concept(:MaxThree) { sub_class_of max_cardinality(:items, 3) }
    concept(:ExactlyThree) { sub_class_of exact_cardinality(:items, 3) }
    concept(:TwoDrinks) { sub_class_of min_cardinality(:drinks, 2) }
    concept(:Pair) { equivalent_to min_cardinality(:items, 2, is_a: :Drink) }
    concept(:AllDrinks) { equivalent_to all_values_from(:items, is_a: :Drink) }
    concept(:Large) { equivalent_to min_cardinality(:items, 3) }
    concept(:LimitedGift) { equivalent_to max_cardinality(:gifts, 1) }
    concept(:NoGifts) { equivalent_to max_cardinality(:gifts, 0) }
  end
end

if $PROGRAM_NAME == __FILE__
  w = GiftSetDemo::Shop.new_world
  w.individual(:coffee)
  order = w.individual(:order, type: %i[Order TwoPaid OneGift MaxThree])
  order.items = [:coffee]
  order.assert_not!(:paid_items, :coffee)
  before = w.reason
  p before.classify_value(:order, :gifts, :coffee)
  puts before.value_evidence(:order, :gifts, :coffee).to_text
  order.retract_not!(:paid_items, :coffee)
  p w.reason(previous: before).classify_value(:order, :gifts, :coffee)
end
