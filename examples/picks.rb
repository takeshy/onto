# frozen_string_literal: true

require "onto"

module PicksDemo
  Cafe = Onto.define(prefix: "https://example.org/picks#") do
    concept :Coffee
    concept :Tea
    concept :Other do
      disjoint_with :Coffee
      disjoint_with :Tea
    end
    concept :Sweet
    concept(:Plain) { disjoint_with :Sweet }

    concept :Pick do
      equivalent_to intersection_of(union_of(:Coffee, :Tea), complement_of(:Sweet))

      def badge = "無糖のコーヒー・紅茶"
    end

    concept(:Order) { property :items, multiple: true }
    concept :PickOrder do
      sub_class_of :Order
      equivalent_to some_values_from(:items, is_a: intersection_of(union_of(:Coffee, :Tea), complement_of(:Sweet)))

      def offer = "対象ドリンクあり"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:order, type: :Order).items = [:iced, :water]
    world.individual(:iced, type: :Coffee)
    world.individual(:water, type: [:Other, :Plain])
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = PicksDemo.new_world
  puts "無糖なのは水だけ  #{world.reason.classify(:order, :PickOrder)}"

  world[:iced].assert_type!(:Plain)
  before = world.reason
  puts before[:iced].badge
  puts before[:order].offer
  puts before.explain_method(:iced, :badge)

  world[:iced].retract_type!(:Plain)
  world[:iced].assert_type!(:Sweet)
  world[:order].close_property!(:items)
  after = world.reason
  puts "変更後の注文  #{after.classify(:order, :PickOrder)}"
  puts "変更後の特典  #{after[:order].respond_to?(:offer)}"
  puts "変更前の特典  #{before[:order].offer}"
end
