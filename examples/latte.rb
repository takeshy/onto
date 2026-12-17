# frozen_string_literal: true

require "onto"

module LatteDemo
  Menu = Onto.define(prefix: "https://example.org/latte#") do
    concept :Drink do
      property :ingredients, multiple: true, inverse_of: :used_in
    end

    concept :Espresso do
      property :used_in, multiple: true
    end

    concept :Latte do
      sub_class_of :Drink
      sub_class_of some_values_from(:ingredients, is_a: :Espresso)
    end

    concept :HouseLatte do
      sub_class_of :Latte
      sub_class_of has_value(:ingredients, :house_shot)
    end

    concept :WithEspresso do
      sub_class_of :Drink
      equivalent_to some_values_from(:ingredients, is_a: :Espresso)

      def coffee_badge = "エスプレッソ入り"
    end
  end

  def self.new_world
    world = Menu.new_world
    world.individual(:special, type: :HouseLatte)
    world.individual(:house_shot, type: :Espresso)
    world.individual(:other, type: :Drink).ingredients = [:house_shot]
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = LatteDemo.new_world
  before = world.reason
  puts "看板ラテの材料  #{before[:special].ingredients.map(&:id)}"
  puts before.explain_method(:special, :coffee_badge)
  puts "同じ材料の飲み物もラテか  #{before[:other].is_a?(LatteDemo::Menu::Latte)}"

  world[:special].retract_type!(:HouseLatte)
  world[:special].assert_type!(:Latte)
  after = world.reason
  puts "通常のラテに変更後の材料  #{after[:special].ingredients.inspect}"
  puts "具体的な材料が不明でも使えるバッジ  #{after[:special].coffee_badge}"
  puts "変更前のバッジ  #{before[:special].coffee_badge}"
end
