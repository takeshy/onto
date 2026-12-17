# frozen_string_literal: true

require "onto"

module PantryDemo
  Cafe = Onto.define(prefix: "https://example.org/pantry#") do
    concept(:Order) { property :items, multiple: true }
    concept(:Product) { property :ingredients, multiple: true, domain: :Product }
    concept(:Plant) { disjoint_with :Dairy }
    concept :Dairy

    concept :PlantOption do
      sub_class_of :Order
      equivalent_to some_values_from(:items, is_a: all_values_from(:ingredients, is_a: :Plant))

      def plant_option = "材料がすべて植物性の商品あり"
    end

    concept :DairyFreeOrder do
      sub_class_of :Order
      equivalent_to all_values_from(:items, is_a: all_values_from(:ingredients, not_a: :Dairy))

      def dairy_free_menu = "全商品で乳製品不使用"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:order, type: :Order).items = [:tea, :latte]
    world.individual(:tea).ingredients = [:leaves]
    world.individual(:latte).ingredients = [:oats]
    world.individual(:leaves, type: :Plant)
    world.individual(:oats, type: :Plant)
    world.individual(:milk, type: :Dairy)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = PantryDemo.new_world
  world[:tea].close_property!(:ingredients)
  puts world.reason.explain_method(:order, :plant_option)
  world[:order].close_property!(:items)
  puts world.reason.explain_not(:order, :DairyFreeOrder)

  world[:latte].close_property!(:ingredients)
  before = world.reason
  puts before[:order].dairy_free_menu

  world[:latte].ingredients = [:milk]
  after = world.reason
  puts after.explain_not(:order, :DairyFreeOrder)
  puts after[:order].plant_option
  puts "変更前の表示  #{before[:order].dairy_free_menu}"
end
