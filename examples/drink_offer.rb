# frozen_string_literal: true

require "onto"

module DrinkOfferDemo
  Shop = Onto.define(prefix: "https://example.org/drink-offer#") do
    concept :Order do
      property :items, multiple: true
      property :paid, sub_property_of: :items, disjoint_with: :gifts, multiple: true
      property :gifts, sub_property_of: :items, multiple: true
      property :beverages, sub_property_of: :items, range: :Drink, multiple: true
      # 排他的な両方の下位にあるので、このプロパティは値を持てない。
      property :both, sub_property_of: %i[paid gifts]
    end
    concept(:Drink) { disjoint_with :Cake }
    concept(:Coffee) { sub_class_of :Drink }
    concept(:Cake)
    concept(:NeedBoth) { sub_class_of min_cardinality(:both, 1) }
    concept(:TwoPaidDrinks) { sub_class_of min_cardinality(:paid, 2, is_a: :Drink) }
    concept(:FreeDrink) { sub_class_of some_values_from(:gifts, is_a: :Drink) }
    concept(:MaxTwoDrinks) { sub_class_of max_cardinality(:items, 2, is_a: :Drink) }
    concept(:ThreeDrinks) { equivalent_to min_cardinality(:items, 3, is_a: :Drink) }
    concept(:NoFreeDrink) { equivalent_to max_cardinality(:gifts, 0, is_a: :Drink) }
    concept(:BeveragesAreDrinks) { equivalent_to all_values_from(:beverages, is_a: :Drink) }
  end
end

if $PROGRAM_NAME == __FILE__
  shop = DrinkOfferDemo::Shop
  puts shop.explain_unsatisfiable(:NeedBoth)
  world = shop.new_world
  order = world.individual(:order, type: %i[Order TwoPaidDrinks MaxTwoDrinks])
  world.individual(:cake, type: :Cake)
  order.gifts = [:cake]
  before = world.reason
  p before.classify(:order, :NoFreeDrink)
  puts before.explain(:order, :NoFreeDrink)
  order.retract_type!(:MaxTwoDrinks)
  order.assert_type!(:FreeDrink)
  puts world.reason(previous: before).explain(:order, :ThreeDrinks)
end
