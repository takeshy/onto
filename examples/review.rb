# frozen_string_literal: true

require "onto"

module ReviewDemo
  Cafe = Onto.define(prefix: "https://example.org/review#") do
    concept(:Order) { property :items, multiple: true }
    concept(:Drink) { property :ingredients, multiple: true }
    concept(:Plant) { disjoint_with :Dairy }
    concept :Dairy

    concept :DairyFree do
      sub_class_of :Drink
      equivalent_to all_values_from(:ingredients, not_a: :Dairy)

      def dairy_free_badge = "乳製品不使用"
    end

    concept :NeedsReview do
      sub_class_of :Order
      equivalent_to some_values_from(:items, is_a: complement_of(:DairyFree))

      def review_notice = "注文内容を要確認"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:order, type: :Order).items = [:latte]
    world.individual(:latte, type: :Drink).ingredients = [:oats]
    world.individual(:oats, type: :Plant)
    world.individual(:milk, type: :Dairy)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = ReviewDemo.new_world
  puts world.reason.classify(:latte, :DairyFree)

  world[:latte].ingredients = [:milk]
  before = world.reason
  result = before.classification(:latte, :DairyFree)
  puts result.status
  puts result.evidence.to_text
  puts before.explain_method(:order, :review_notice)

  world[:latte].ingredients = [:oats]
  world[:latte].close_property!(:ingredients)
  world[:order].close_property!(:items)
  after = world.reason
  puts after.classify(:latte, :DairyFree)
  puts after[:latte].dairy_free_badge
  puts "変更後の注文の判定  #{after.classify(:order, :NeedsReview)}"
  puts "変更前の注文の表示  #{before[:order].review_notice}"
end
