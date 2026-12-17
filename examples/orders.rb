# frozen_string_literal: true

require "onto"

module OrdersDemo
  Shop = Onto.define(prefix: "https://example.org/orders#") do
    concept :Order do
      property :items, multiple: true
      property :buyer, multiple: true, functional: true
    end
    concept :SmallOrder do
      sub_class_of :Order
      equivalent_to max_cardinality(:items, 2)
    end
    concept :PairOrder do
      sub_class_of :Order
      equivalent_to exact_cardinality(:items, 2)

      def offer = "ペア割引"
    end
    concept :Member do
      property :favorite, multiple: true

      def member_badge = "会員"
    end
  end

  def self.new_world
    world = Shop.new_world
    world.individual(:order, type: :Order) do |order|
      order.items = [:latte, :cake]
      order.buyer = [:online, :store]
      order.close_property!(:items)
    end
    world.individual(:latte)
    world.individual(:cake)
    world.individual(:online, type: :Member).favorite = [:latte]
    world.individual(:store)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = OrdersDemo.new_world
  before = world.reason
  puts before.explain(:order, :SmallOrder)
  puts before.explain_not(:order, :PairOrder)
  puts before.identity_evidence(:online, :store).to_text
  puts before[:store].member_badge

  world.assert_different!(:latte, :cake)
  world[:order].buyer = [:online]
  after = world.reason
  puts after.explain_method(:order, :offer)
  puts "変更後の店頭 ID は会員か  #{after[:store].respond_to?(:member_badge)}"
  puts "変更前の店頭 ID  #{before[:store].member_badge}"
end
