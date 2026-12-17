# frozen_string_literal: true

require "onto"

module RegionsDemo
  Regions = Onto.define(prefix: "https://example.org/regions#") do
    concept :InsideCountry do
      sub_class_of :Region
      equivalent_to some_values_from(:located_in, is_a: :Country)

      def country_badge
        "国内"
      end
    end

    concept :Region do
      property :located_in, multiple: true, inverse_of: :contains, transitive: true
      property :contains, multiple: true
    end

    concept :Country do
      sub_class_of :Region
    end
  end

  def self.new_world
    world = Regions.new_world
    world.individual(:kyoto, type: :Region).located_in = :kansai
    world.individual(:japan, type: :Country).contains = :kansai
    world.individual(:kansai, type: :Region)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = RegionsDemo.new_world
  before = world.reason
  puts "京都の所属先  #{before[:kyoto].located_in.map(&:id).join(', ')}"
  puts "日本に含まれる地域  #{before[:japan].contains.map(&:id).join(', ')}"
  puts "京都のバッジ  #{before[:kyoto].country_badge}"
  puts before.explain_method(:kyoto, :country_badge)

  puts "\n日本から関西への参照を削除"
  world[:japan].contains = []
  puts before.diff(world.reason).explain
end
