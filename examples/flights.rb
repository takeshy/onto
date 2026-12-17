# frozen_string_literal: true

require "onto"

module FlightsDemo
  Menu = Onto.define(prefix: "https://example.org/flights#") do
    concept(:Tray) { property :items, multiple: true }

    concept :BrewPair do
      sub_class_of :Tray
      equivalent_to exact_cardinality(:items, 2, is_a: union_of(:Coffee, :Tea))

      def pair_discount = "コーヒー・紅茶の2杯割引"
    end

    concept :TwoOrMoreBrews do
      sub_class_of :Tray
      equivalent_to min_cardinality(:items, 2, is_a: union_of(:Coffee, :Tea))
    end

    concept :TwoNonSweets do
      sub_class_of :Tray
      equivalent_to min_cardinality(:items, 2, is_a: complement_of(:Sweet))

      def share_card = "菓子以外が2点以上"
    end

    concept :SingleBrew do
      sub_class_of :Tray
      sub_class_of max_cardinality(:items, 1, is_a: union_of(:Coffee, :Tea))
    end

    concept :SweetsOnly do
      sub_class_of :Tray
      sub_class_of max_cardinality(:items, 0, is_a: complement_of(:Sweet))
    end

    concept(:Drink) { disjoint_with :Sweet }
    concept(:Coffee) { sub_class_of :Drink }
    concept(:Tea) { sub_class_of :Drink }
    concept :Sweet
  end

  def self.new_world
    world = Menu.new_world
    world.individual(:tray, type: :Tray) do |tray|
      tray.items = [:coffee, :blend, :cake]
      tray.close_property!(:items)
    end
    world.individual(:coffee, type: :Coffee)
    world.individual(:blend, type: [:Coffee, :Tea])
    world.individual(:cake, type: :Sweet)
    world.assert_different!(:coffee, :blend)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = FlightsDemo.new_world
  before = world.reason
  puts before.explain_method(:tray, :pair_discount)
  puts before[:tray].share_card

  world[:cake].retract_type!(:Sweet)
  after = world.reason
  puts after.explain_not(:tray, :BrewPair)
  puts "変更後に割引できるか  #{after[:tray].respond_to?(:pair_discount)}"
  puts "変更後の案内  #{after[:tray].share_card}"
  puts "変更前の割引  #{before[:tray].pair_discount}"
end
