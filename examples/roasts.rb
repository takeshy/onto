# frozen_string_literal: true

require "onto"

module RoastsDemo
  Cafe = Onto.define(prefix: "https://example.org/roasts#") do
    concept(:Order) { property :items, multiple: true }
    concept(:Product) { property :beans, multiple: true, domain: :Product }

    concept :LocalOrder do
      sub_class_of :Order
      equivalent_to some_values_from(:items, is_a: some_values_from(:beans, is_a: :LocalBean))

      def origin_badge = "地元産の豆を使った商品あり"
    end

    concept :AllLocalOrder do
      sub_class_of :Order
      equivalent_to all_values_from(:items, is_a: some_values_from(:beans, is_a: :LocalBean))

      def local_menu = "全商品に地元産の豆を使用"
    end

    concept(:LocalBean) { disjoint_with :ImportedBean }
    concept :ImportedBean
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:order, type: :Order).items = [:latte, :mocha]
    world.individual(:latte).beans = [:local, :imported]
    world.individual(:mocha).beans = [:local]
    world.individual(:local, type: :LocalBean)
    world.individual(:imported, type: :ImportedBean)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = RoastsDemo.new_world
  puts world.reason.explain_method(:order, :origin_badge)
  world[:order].close_property!(:items)
  before = world.reason
  puts before[:order].local_menu

  world[:mocha].beans = [:imported]
  puts world.reason.explain_not(:order, :AllLocalOrder)
  world[:mocha].close_property!(:beans)
  after = world.reason
  puts after.explain_not(:order, :AllLocalOrder)
  puts after[:order].origin_badge
  puts "変更前の案内  #{before[:order].local_menu}"
end
