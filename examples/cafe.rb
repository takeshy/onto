# frozen_string_literal: true

require "onto"

module CafeDemo
  CafeOntology = Onto.define(prefix: "http://example.org/cafe#") do
    title "カフェ商品オントロジー"
    version "1.0"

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

    concept :ContainsCoffee do
      sub_class_of :Drink
      equivalent_to some_values_from(:ingredients, is_a: :CoffeeBean)

      def coffee_badge
        "コーヒー入り"
      end
    end

    concept :Blend do
      sub_class_of :Drink
      equivalent_to min_cardinality(:ingredients, 2)

      def blend_badge
        "材料2種以上"
      end
    end

    concept :DairyFree do
      pref_label "乳製品不使用", lang: :ja
      pref_label "Dairy-free", lang: :en
      alt_label "乳製品なし", lang: :ja
      definition "すべての材料が乳製品と排他的な飲料", lang: :ja
      sub_class_of :Drink
      equivalent_to all_values_from(:ingredients, not_a: :Dairy)

      def allergy_badge
        "🌿 乳製品不使用"
      end
    end
  end

  MenuProfile = Onto.profile(CafeOntology) do
    target :Drink do
      required :price
      min_value :price, 0
      required :ingredients
      registered :ingredients
      closed :ingredients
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
    world.assert_different!(:espresso, :oat_milk)
    world
  end

  def close_ingredients(world)
    world[:oat_milk].close_property!(:made_from)
    world[:oat_latte].close_property!(:ingredients)
  end

  def run
    world = new_world
    puts "1. 材料と原料が未閉鎖"
    initial = world.reason
    drink = initial[:oat_latte]
    puts "#{drink.label}  #{drink.coffee_badge}  #{drink.blend_badge}"
    puts initial.explain_not(:oat_latte, :DairyFree)
    MenuProfile.validate(initial).violations.each do |issue|
      puts "掲載前の確認  #{issue.id}  #{issue.message}"
    end

    puts "\n2. 原料と材料を閉鎖"
    close_ingredients(world)
    before = world.reason
    latte = before[:oat_latte]
    puts "oat_milk の型は #{before[:oat_milk].all_types.join(', ')}"
    puts "#{latte.label}  #{latte.coffee_badge}  #{latte.blend_badge}  #{latte.allergy_badge}"
    puts "掲載条件を満たすか  #{MenuProfile.validate(before).valid?}"
    category = CafeOntology.lookup("乳製品なし", lang: :ja).first.meta
    puts "#{category.label(:ja)}の飲料  #{before.instances_of(category.name).map(&:id).join(', ')}"
    puts "オーツ麦を原料とする材料  #{before.subjects(:made_from, :oats).map(&:id).join(', ')}"
    puts before.explain_method(:oat_latte, :allergy_badge)

    puts "\n3. オーツミルクを牛乳に変更"
    world[:oat_latte].ingredients = [:espresso, :cow_milk]
    after = world.reason
    changed = after[:oat_latte]
    puts "#{changed.label}  #{changed.coffee_badge}  #{changed.blend_badge}"
    puts before.diff(after).explain
    puts "変更後に乳製品不使用バッジを表示できるか  #{changed.respond_to?(:allergy_badge)}"
    puts "変更前のバッジ  #{latte.allergy_badge}"
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV
  in []
    CafeDemo.run
  in ["--shacl"]
    puts CafeDemo::MenuProfile.to_shacl
  in ["--turtle"] | ["--mermaid"] | ["--mermaid", "DairyFree" | "ContainsCoffee" | "Blend"]
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    snapshot = world.reason
    if ARGV.first == "--turtle"
      puts snapshot.to_turtle
    else
      puts snapshot.to_mermaid(:oat_latte, ARGV.fetch(1, "DairyFree").to_sym)
    end
  else
    abort "使い方: ruby #{$PROGRAM_NAME} [--turtle | --shacl | --mermaid [DairyFree | ContainsCoffee | Blend]]"
  end
end
