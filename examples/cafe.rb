# frozen_string_literal: true

require "onto"

module CafeDemo
  CafeOntology = Onto.define(prefix: "http://example.org/cafe#") do
    concept :Drink do
      property :ingredients, type: :object, multiple: true
      property :price, type: :integer
      property :note, type: :string

      def label
        "#{id} (¥#{price})"
      end
    end

    concept :Ingredient do
      property :made_from, multiple: true
    end

    concept :Plant do
      sub_class_of :Ingredient
      disjoint_with :Dairy  # 定義前でもよい
    end

    concept :Dairy do
      sub_class_of :Ingredient
    end

    concept :CoffeeBean do
      sub_class_of :PlantBased  # 親の定義より先に宣言
    end

    concept :PlantBased do
      sub_class_of :Ingredient
      disjoint_with :Dairy
    end

    concept :NonDairyIngredient do
      sub_class_of :Ingredient
      disjoint_with :Dairy
      equivalent_to all_values_from(:made_from, not_a: :Dairy)
    end

    concept :DairyFree do
      sub_class_of :Drink
      equivalent_to all_values_from(:ingredients, not_a: :Dairy)

      def allergy_badge
        "🌿 乳製品不使用"
      end
    end
  end

  module_function

  def new_world
    world = CafeOntology.new_world
    world.individual(:oat_latte, type: :Drink) do |d|
      d.ingredients = [:espresso, :oat_milk]
      d.price = 850
      d.note = "氷少なめ"
    end
    world.individual(:espresso, type: :CoffeeBean)
    world.individual(:oats, type: :Plant)
    world.individual(:oat_milk, type: :Ingredient) { |m| m.made_from = [:oats] }
    world.individual(:cow_milk, type: :Dairy)
    world
  end

  def close_ingredients(world)
    world[:oat_milk].close_property!(:made_from)
    world[:oat_latte].close_property!(:ingredients)
  end

  def run
    world = new_world
    puts "1. 材料と原料が未閉鎖"
    puts world.reason.explain_not(:oat_latte, :DairyFree)

    puts "\n2. 原料と材料を閉鎖"
    close_ingredients(world)
    before = world.reason
    latte = before[:oat_latte]
    puts "oat_milk の型は #{before[:oat_milk].all_types.join(', ')}"
    puts "#{latte.label}  #{latte.allergy_badge}"

    puts "\n3. オーツミルクを牛乳に変更"
    world[:oat_latte].ingredients = [:espresso, :cow_milk]
    after = world.reason
    puts after.explain_not(:oat_latte, :DairyFree)
    puts "変更後にバッジを表示できるか  #{after[:oat_latte].respond_to?(:allergy_badge)}"
    puts "変更前のバッジ  #{latte.allergy_badge}"
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV
  when []
    CafeDemo.run
  when ["--turtle"], ["--mermaid"]
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    snapshot = world.reason
    puts ARGV.first == "--turtle" ? snapshot.to_turtle : snapshot.to_mermaid(:oat_latte, :DairyFree)
  else
    abort "使い方: ruby #{$PROGRAM_NAME} [--turtle | --mermaid]"
  end
end
