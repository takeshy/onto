# frozen_string_literal: true

require "onto"

module SetsDemo
  Menu = Onto.define(prefix: "https://example.org/sets#") do
    concept(:SetMenu) { property :items, multiple: true }
    concept(:Drink) { disjoint_with :Dessert }
    concept(:Latte) { sub_class_of :Drink }
    concept :Dessert

    concept :EnoughDrinks do
      sub_class_of :SetMenu
      equivalent_to min_cardinality(:items, 2, is_a: :Drink)
    end
    concept :SmallSet do
      sub_class_of :SetMenu
      equivalent_to max_cardinality(:items, 2, is_a: :Drink)
    end
    concept :DrinkPair do
      sub_class_of :SetMenu
      equivalent_to exact_cardinality(:items, 2, is_a: :Drink)

      def coupon = "ドリンク2杯割引"
    end
    concept :SingleDrinkSet do
      sub_class_of :SetMenu
      sub_class_of max_cardinality(:items, 1, is_a: :Drink)
    end
  end

  def self.new_world
    world = Menu.new_world
    world.individual(:set, type: :SetMenu).items = [:latte, :tea, :cake]
    world.individual(:latte, type: :Latte)
    world.individual(:tea, type: :Drink)
    world.individual(:cake, type: :Dessert)
    world.assert_different!(:latte, :tea)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = SetsDemo.new_world
  puts world.reason.explain_not(:set, :DrinkPair)
  world[:set].close_property!(:items)
  before = world.reason
  puts before.explain_method(:set, :coupon)

  world[:cake].retract_type!(:Dessert)
  after = world.reason
  puts after.explain_not(:set, :DrinkPair)
  puts "変更後の割引対象  #{after[:set].respond_to?(:coupon)}"
  puts "変更前のクーポン  #{before[:set].coupon}"
end
