# frozen_string_literal: true

require "onto"

module CombinationDemo
  Menu = Onto.define(prefix: "https://example.org/combinations#") do
    concept :Special do
      equivalent_to intersection_of(:Drink, some_values_from(:items, is_a: :Bean),
                                    union_of(:Seasonal, has_value(:promo, true)))
      def badge = "special"
    end
    concept(:Plain) { equivalent_to complement_of(has_value(:promo, true)) }
    concept(:Small) { equivalent_to intersection_of(:Drink, max_cardinality(:items, 1)) }
    concept(:Choice) { equivalent_to union_of(:Seasonal, all_values_from(:items, is_a: :Bean)) }
    concept(:Seasonal)
    concept(:Bean)
    concept :Drink do
      property :items, multiple: true
      property :promo, type: :boolean
    end
  end

  def self.world
    w = Menu.new_world
    w.individual(:latte, type: :Drink) do |d|
      d.items = [:coffee]
      d.close_property!(:items)
      d.promo = true
    end
    w.individual(:coffee, type: :Bean)
    w
  end
end

if $PROGRAM_NAME == __FILE__
  snapshot = CombinationDemo.world.reason
  puts snapshot[:latte].badge
  puts snapshot.explain(:latte, :Special)
end
