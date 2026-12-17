# frozen_string_literal: true

require "onto"

module ServiceDemo
  Cafe = Onto.define(prefix: "https://example.org/service#") do
    concept :CafeOrder do
      equivalent_to union_of(:DineIn, :Takeaway)

      def receipt = "カフェの注文票"
    end

    concept(:NotDineIn) { equivalent_to complement_of(:DineIn) }
    concept(:NotTakeaway) { equivalent_to complement_of(:Takeaway) }
    concept(:OutsideCafe) { equivalent_to complement_of(:CafeOrder) }
    concept(:CounterOrder) { sub_class_of union_of(:DineIn, :Takeaway) }

    concept :Order
    concept :DineIn do
      sub_class_of :Order
      disjoint_with :Takeaway

      def table_service = "テーブルへお届け"
    end

    concept :Takeaway do
      sub_class_of :Order

      def pack = "持ち帰り用に包装"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:coffee, type: :CafeOrder)
    world.individual(:tea, type: :DineIn)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = ServiceDemo.new_world
  before = world.reason
  puts before.explain(:coffee, :Order)
  puts before.explain_method(:tea, :receipt)
  puts "注文方法が未確定のときに包装できるか  #{before[:coffee].respond_to?(:pack)}"

  world[:coffee].assert_type!(:NotDineIn)
  after = world.reason
  puts after.explain_method(:coffee, :pack)
  puts after[:coffee].pack

  world[:coffee].retract_type!(:NotDineIn)
  puts "撤回後も包装できるか  #{world.reason[:coffee].respond_to?(:pack)}"
  puts "撤回前の注文  #{after[:coffee].pack}"
end
