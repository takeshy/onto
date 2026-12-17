# frozen_string_literal: true

require "onto"

module TastingDemo
  Menu = Onto.define(prefix: "https://example.org/tasting#") do
    concept :Box do
      property :items, multiple: true
    end

    concept :TastingBox do
      sub_class_of :Box
      equivalent_to all_values_from(:items, is_a: union_of(:Coffee, :Tea))

      def menu_card = "コーヒー・紅茶の飲み比べ"
    end

    concept :HasDrinkChoice do
      sub_class_of :Box
      equivalent_to some_values_from(:items, is_a: union_of(:Coffee, :Tea))

      def brew_guide = "抽出ガイド付き"
    end

    concept :HasNonCoffee do
      sub_class_of :Box
      equivalent_to some_values_from(:items, is_a: complement_of(:Coffee))

      def alternative = "コーヒー以外もあり"
    end

    concept :CoffeeFreeBox do
      sub_class_of :Box
      equivalent_to all_values_from(:items, is_a: complement_of(:Coffee))
    end

    concept(:NoCoffee) { equivalent_to complement_of(:Coffee) }
    concept(:DrinkChoice) { equivalent_to union_of(:Coffee, :Tea) }
    concept :Drink
    concept :Coffee do
      sub_class_of :Drink
      disjoint_with :Tea
    end

    concept :Tea do
      sub_class_of :Drink

      def steep = "茶葉を蒸らす"
    end

    concept(:Snack) { disjoint_with :Drink }
  end

  def self.new_world
    world = Menu.new_world
    world.individual(:gift, type: :TastingBox).items = [:sample]
    world.individual(:sample)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = TastingDemo.new_world
  before = world.reason
  puts before.explain_method(:gift, :brew_guide)
  puts "種類が未確定のときに紅茶を淹れられるか  #{before[:sample].respond_to?(:steep)}"

  world[:sample].assert_type!(:NoCoffee)
  after = world.reason
  puts after.explain_method(:sample, :steep)
  puts after[:gift].alternative
  puts after[:sample].steep

  world[:sample].retract_type!(:NoCoffee)
  puts "撤回後も紅茶を淹れられるか  #{world.reason[:sample].respond_to?(:steep)}"
  puts "撤回前の淹れ方  #{after[:sample].steep}"
end
