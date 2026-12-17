# frozen_string_literal: true

require "onto"

module BundlesDemo
  Cafe = Onto.define(prefix: "https://example.org/bundles#") do
    concept(:Order) { property :sets, multiple: true }
    concept(:Bundle) { property :contents, multiple: true, domain: :Bundle }
    concept(:Drink) { disjoint_with :Snack }
    concept :Snack

    concept :GroupOrder do
      sub_class_of :Order
      equivalent_to some_values_from(:sets, is_a: min_cardinality(:contents, 2, is_a: :Drink))

      def group_offer = "飲み物が2杯以上のセットあり"
    end

    concept :PairOrder do
      sub_class_of :Order
      equivalent_to some_values_from(:sets, is_a: exact_cardinality(:contents, 2, is_a: :Drink))

      def pair_offer = "飲み物がちょうど2杯のセットあり"
    end

    concept :SmallOrder do
      sub_class_of :Order
      equivalent_to all_values_from(:sets, is_a: max_cardinality(:contents, 2, is_a: :Drink))

      def small_menu = "どのセットも飲み物は2杯まで"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:order, type: :Order).sets = [:combo]
    world.individual(:combo).contents = [:tea, :coffee, :cake]
    world.individual(:tea, type: :Drink)
    world.individual(:coffee, type: :Drink)
    world.individual(:cake, type: :Snack)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = BundlesDemo.new_world
  puts world.reason.explain_not(:order, :GroupOrder)
  world.assert_different!(:tea, :coffee)
  puts world.reason[:order].group_offer

  world[:combo].close_property!(:contents)
  world[:order].close_property!(:sets)
  before = world.reason
  puts before.explain_method(:order, :pair_offer)
  puts before[:order].small_menu

  world.retract_different!(:tea, :coffee)
  world.assert_same!(:tea, :coffee)
  after = world.reason
  puts after.explain_not(:order, :PairOrder)
  puts after[:order].small_menu
  puts "変更前の表示  #{before[:order].pair_offer}"
end
