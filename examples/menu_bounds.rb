# frozen_string_literal: true

require "onto"

module MenuBoundsDemo
  Menu = Onto.define(prefix: "https://example.org/menu-bounds#") do
    concept(:Order) { property :items, multiple: true }
    concept :Drink do
      disjoint_with :Cake
      def serve = :pour
    end
    concept(:Cake)
    concept :Cup do
      disjoint_with :Drink
      disjoint_with :Cake
    end

    concept(:TwoDrinks) { sub_class_of min_cardinality(:items, 2, is_a: :Drink) }
    concept(:WithCake) { sub_class_of some_values_from(:items, is_a: :Cake) }
    concept(:MaxTwo) { sub_class_of max_cardinality(:items, 2) }
    concept(:MaxThree) { sub_class_of max_cardinality(:items, 3) }
    concept(:MinThree) { sub_class_of min_cardinality(:items, 3) }
    concept(:MenuOnly) { sub_class_of all_values_from(:items, is_a: union_of(:Drink, :Cake)) }
    concept(:OneCake) { sub_class_of max_cardinality(:items, 1, is_a: :Cake) }
    concept(:OneDrink) { sub_class_of max_cardinality(:items, 1, is_a: :Drink) }

    concept(:OnlyDrinks) { equivalent_to all_values_from(:items, is_a: :Drink) }
    concept(:NoCakes) { equivalent_to all_values_from(:items, not_a: :Cake) }
    concept(:LimitedCake) { equivalent_to max_cardinality(:items, 1, is_a: :Cake) }
    concept(:Pair) { equivalent_to min_cardinality(:items, 2, is_a: :Drink) }
    concept(:OnlyMenu) { equivalent_to all_values_from(:items, is_a: union_of(:Drink, :Cake)) }
  end
end

if $PROGRAM_NAME == __FILE__
  w = MenuBoundsDemo::Menu.new_world
  w.individual(:x)
  w.individual(:order, type: %i[TwoDrinks MaxTwo]).items = [:x]
  w.individual(:set, type: %i[MenuOnly MinThree OneCake])
  before = w.reason
  p before[:x].serve
  puts before.explain(:set, :Pair)
  w[:order].retract_type!(:MaxTwo)
  after = w.reason(previous: before)
  p after.classify(:x, :Drink)
  p after[:x].respond_to?(:serve)
end
