# frozen_string_literal: true

require "onto"

module PricesDemo
  Menu = Onto.define(prefix: "https://example.org/prices#") do
    concept :Product do
      property :price, type: :integer, multiple: true, domain: :Product
      property :label, type: :string
    end

    concept :Cheap do
      sub_class_of :Product
      equivalent_to data_some_values_from(:price, lt: 500)

      def price_badge = "500円未満"
    end

    concept :LunchOffer do
      sub_class_of :Product
      equivalent_to data_some_values_from(:price, gte: 300, lt: 500)
    end

    concept :ShortLabel do
      sub_class_of :Product
      equivalent_to data_some_values_from(:label, min_length: 1, max_length: 4)

      def print_label = "短い商品名"
    end

    concept :BudgetMenu do
      sub_class_of :Product
      sub_class_of data_all_values_from(:price, gte: 0, lt: 500)
    end

    concept :LowPricesOnly do
      sub_class_of :Product
      equivalent_to data_all_values_from(:price, lt: 500)
    end

    concept :FixedOffer do
      sub_class_of :BudgetMenu
      sub_class_of data_some_values_from(:price, gt: 498)
    end

    concept(:PricedAt499) { equivalent_to has_value(:price, 499) }
  end

  def self.new_world
    world = Menu.new_world
    world.individual(:latte) do |item|
      item.price = [550, 480]
      item.label = "ラテ"
    end
    world.individual(:special, type: :FixedOffer)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = PricesDemo.new_world
  before = world.reason
  puts before.explain_method(:latte, :price_badge)
  puts before.explain(:latte, :ShortLabel)
  puts before.value_evidence(:special, :price, 499).to_text

  world[:latte].price = [550, 500]
  after = world.reason
  puts after.explain_not(:latte, :Cheap)
  puts "変更後に価格バッジを使えるか  #{after[:latte].respond_to?(:price_badge)}"
  puts "変更後の商品名  #{after[:latte].print_label}"
  puts "変更前の価格バッジ  #{before[:latte].price_badge}"
end
