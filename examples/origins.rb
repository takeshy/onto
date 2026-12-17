# frozen_string_literal: true

require "onto"

module OriginsDemo
  Menu = Onto.define(prefix: "https://example.org/origins#") do
    property_chain [:ingredients, :made_from], implies: :derived_from

    concept :Product do
      property :main_ingredients, multiple: true, sub_property_of: :ingredients
      property :ingredients, multiple: true, domain: :Product, range: :Ingredient
      property :derived_from, multiple: true, inverse_of: :source_for
      property :pairs_with, multiple: true, symmetric: true
    end

    concept :Ingredient do
      property :made_from, multiple: true, transitive: true
      property :source_for, multiple: true
    end

    concept(:Oat) { sub_class_of :Ingredient }

    concept :OatBased do
      sub_class_of :Product
      equivalent_to some_values_from(:derived_from, is_a: :Oat)

      def grain_badge = "オーツ麦由来"
    end
  end

  def self.new_world
    world = Menu.new_world
    world.individual(:latte).main_ingredients = [:oat_milk]
    world.individual(:oat_milk).made_from = [:oats]
    world.individual(:oats, type: :Oat)
    world.individual(:cookie, type: :Product).pairs_with = [:latte]
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = OriginsDemo.new_world
  before = world.reason
  latte = before[:latte]
  puts "材料  #{latte.ingredients.map(&:id)}"
  puts "由来  #{latte.derived_from.map(&:id)}"
  puts "おすすめの組み合わせ  #{latte.pairs_with.map(&:id)}"
  puts before.explain_method(:latte, :grain_badge)

  world[:latte].main_ingredients = []
  after = world.reason
  puts "変更後にバッジを使えるか  #{after[:latte].respond_to?(:grain_badge)}"
  puts "変更前のバッジ  #{latte.grain_badge}"
end
