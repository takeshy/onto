# frozen_string_literal: true

require "onto"

module AccountsDemo
  Shop = Onto.define(prefix: "https://example.org/accounts#") do
    concept :Customer do
      property :purchases, multiple: true
    end

    concept :Member do
      sub_class_of :Customer
      disjoint_with :Guest

      def member_badge = "会員"
    end
    concept(:Guest) { sub_class_of :Customer }

    concept :Order do
      property :buyer, multiple: true, functional: true, inverse_of: :purchases
    end
    concept :MemberOrder do
      sub_class_of :Order
      equivalent_to some_values_from(:buyer, is_a: :Member)

      def points = 10
    end
  end

  def self.new_world
    world = Shop.new_world
    world.individual(:online, type: :Member)
    world.individual(:app, type: :Customer)
    world.individual(:store, type: :Customer)
    world.individual(:receipt, type: :Order).buyer = [:store]
    world.assert_same!(:online, :app)
    world.assert_same!(:app, :store)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = AccountsDemo.new_world
  before = world.reason
  puts before.identity_evidence(:online, :store).to_text
  puts before.explain_method(:receipt, :points)
  puts "オンラインの購入履歴  #{before[:online].purchases.map(&:id)}"

  world.retract_same!(:store, :app)
  after = world.reason
  puts before.diff(after).explain
  puts "変更後のポイント対象  #{after[:receipt].respond_to?(:points)}"
  puts "変更前のポイント  #{before[:receipt].points}"
end
