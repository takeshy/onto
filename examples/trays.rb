# frozen_string_literal: true

require "onto"

module TraysDemo
  Cafe = Onto.define(prefix: "https://example.org/trays#") do
    concept(:Tray) { property :cups, multiple: true }
    concept(:Cup) { property :ingredients, multiple: true }
    concept(:Coffee) { sub_class_of :Plant }
    concept(:Plant) { disjoint_with :Dairy }
    concept :Dairy

    concept :CoffeePair do
      sub_class_of :Tray
      equivalent_to min_cardinality(:cups, 2, is_a: some_values_from(:ingredients, is_a: :Coffee))

      def pair_offer = "コーヒー入りが2杯以上"
    end

    concept :Light do
      sub_class_of :Tray
      equivalent_to max_cardinality(:cups, 1, is_a: some_values_from(:ingredients, is_a: :Coffee))
    end

    concept :PlantDuo do
      sub_class_of :Tray
      equivalent_to exact_cardinality(:cups, 2, is_a: all_values_from(:ingredients, is_a: :Plant))

      def plant_offer = "材料がすべて植物由来の飲み物がちょうど2杯"
    end

    concept :DoubleShotTray do
      sub_class_of :Tray
      equivalent_to min_cardinality(:cups, 1, is_a: exact_cardinality(:ingredients, 2, is_a: :Coffee))
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:tray, type: :Tray).cups = [:hot, :iced]
    world.individual(:hot, type: :Cup).ingredients = [:shot1, :shot2]
    world.individual(:iced, type: :Cup).ingredients = [:shot1]
    world.individual(:shot1, type: :Coffee)
    world.individual(:shot2, type: :Coffee)
    world.individual(:milk, type: :Dairy)
    world.assert_different!(:shot1, :shot2)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = TraysDemo.new_world
  puts "2杯の相異性が未確定  #{world.reason.classify(:tray, :CoffeePair)}"
  world.assert_different!(:hot, :iced)
  puts world.reason[:tray].pair_offer

  [:hot, :iced].each { |cup| world[cup].close_property!(:ingredients) }
  world[:tray].close_property!(:cups)
  before = world.reason
  puts before[:tray].plant_offer
  puts before.explain(:tray, :DoubleShotTray)

  world[:iced].ingredients = [:milk]
  after = world.reason
  puts "変更後の判定  #{after.classify(:tray, :CoffeePair)}"
  puts "変更後の特典  #{after[:tray].respond_to?(:pair_offer)}"
  puts "変更前の特典  #{before[:tray].pair_offer}"
end
