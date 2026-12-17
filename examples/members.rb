# frozen_string_literal: true

require "onto"

module MembersDemo
  Cafe = Onto.define(prefix: "https://example.org/members#") do
    concept :Shop do
      property :registry, inverse_functional: true
    end
    concept :Member do
      property :shop, multiple: true
      property :number, type: :string, multiple: true
      has_key :shop, :number
    end
    concept :Gold do
      sub_class_of :Member

      def gold_badge = "ゴールド会員"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:entry)
    world.individual(:east, type: :Shop).registry = :entry
    world.individual(:west, type: :Shop).registry = :entry
    world.individual(:app, type: :Gold) do |m|
      m.shop = :east
      m.number = "A"
    end
    world.individual(:store, type: :Member) do |m|
      m.shop = :west
      m.number = "A"
    end
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = MembersDemo.new_world
  before = world.reason
  puts before.identity_evidence(:app, :store).to_text
  puts before[:store].gold_badge

  world[:store].number = "B"
  after = world.reason
  puts "番号変更後の店頭 ID に特典があるか  #{after[:store].respond_to?(:gold_badge)}"
  puts "変更前の店頭 ID  #{before[:store].gold_badge}"
end
