# frozen_string_literal: true

require "onto"

module OffersDemo
  Cafe = Onto.define(prefix: "https://example.org/offers#") do
    concept :Order do
      property :member, type: :boolean
      property :coupon, type: :string
    end
    concept :MemberOffer do
      sub_class_of :Order
      equivalent_to has_value(:member, true)

      def offer = "会員割引"
    end
    concept :CouponOffer do
      sub_class_of :Order
      equivalent_to has_value(:coupon, "SPRING")

      def offer = "春のクーポン"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:order, type: :Order).member = true
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = OffersDemo.new_world
  original = world.reason
  trial = original.what_if { |copy| copy[:order].coupon = "SPRING" }
  puts trial.explain
  puts trial.after.explain_method(:order, :offer)
  puts "仮変更後  #{trial.after[:order].offer}"
  puts "変更前  #{original[:order].offer}"

  blocked = trial.after.what_if { |copy| copy.assert_not!(:order, :coupon, "SPRING") }
  puts blocked.conflicts.first.to_text
end
