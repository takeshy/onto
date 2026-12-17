# frozen_string_literal: true

require "onto"

module ShopDemo
  Products = Onto.fragment(:products) do
    concept :Product do
      property :price, type: :integer
    end
    concept(:Coffee) { sub_class_of :Product }
  end

  Customers = Onto.fragment(:customers) do
    concept :Customer
    concept(:Member) { sub_class_of :Customer }
  end

  Orders = Onto.fragment(:orders) do
    import Products, Customers
    concept :Order do
      property :items, multiple: true, range: :Product
      property :buyer, range: :Customer
      property :code, type: :string
      property :takeout, type: :boolean
      property :pickup, type: :string
    end
    concept :Reward do
      equivalent_to intersection_of(:Order, some_values_from(:buyer, is_a: :Member),
                                     some_values_from(:items, is_a: :Coffee))
      def points = 10
    end
  end

  Shop = Onto.define(prefix: "https://example.org/shop#") do
    import Orders
    title "Coffee shop"
    version "1"
  end

  Checkout = Onto.profile(Shop) do
    target :Order do
      min_count :items, 1
      max_count :items, 10
      pattern :code, /\A[A-Z][0-9]+\z/
      required_if :pickup, takeout: true
    end
    target(:Product) { max_value :price, 5000 }
  end

  def self.world
    w = Shop.new_world
    w.individual(:coffee, type: :Coffee).price = 500
    w.individual(:aya, type: :Member)
    w.individual(:order, type: :Order) do |o|
      o.items = [:coffee]
      o.buyer = :aya
      o.code = "A12"
      o.takeout = true
    end
    w
  end
end

if $PROGRAM_NAME == __FILE__
  world = ShopDemo.world
  s = world.reason
  puts "points = #{s[:order].points}"
  puts ShopDemo::Checkout.validate(s).violations.map(&:message)
  world[:order].pickup = "12:30"
  puts "valid = #{ShopDemo::Checkout.validate(world.reason(previous: s)).valid?}"
  world.assert_not_type!(:aya, :Member)
  world.repairs.candidates.each { |candidate| puts candidate.explain }
end
