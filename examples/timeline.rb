# frozen_string_literal: true

require_relative "shop"
require "tmpdir"

module TimelineDemo
  ChangeDate = Date.new(2027, 1, 1)

  def self.build
    world = ShopDemo.world
    world[:aya].retract_type!(:Member)
    world[:order].pickup = "12:00"
    timeline = world.timeline
    timeline.source(:members, name: "会員台帳")
    timeline.source(:prices, name: "価格表")
    timeline.assert_type(:aya, :Member, valid_from: Date.new(2026, 1, 1),
                         valid_until: ChangeDate, source: :members)
    timeline.set(:coffee, :price, 650, valid_from: ChangeDate, source: :prices)
    timeline
  end
end

if $PROGRAM_NAME == __FILE__
  timeline = TimelineDemo.build
  if ARGV.first == "--turtle"
    puts timeline.to_turtle(at: ARGV[1] && Date.iso8601(ARGV[1]))
    exit
  end

  date = TimelineDemo::ChangeDate
  before = timeline.reason(at: date - 1)
  after = timeline.reason(at: date, previous: before)
  puts "before = #{before[:coffee].price}, #{before[:order].points}"
  puts "after = #{after[:coffee].price}, #{after.classify(:aya, :Member)}, #{after[:order].respond_to?(:points)}"
  puts timeline.diff(from: date - 1, to: date).explain

  contract = Onto.contract(timeline.schema) { responds_to :order, :points, provided_by: :Reward }
  report = timeline.validate(contract, during: (date - 1)...(date + 1))
  puts "first failure = #{report.first_failure.at}"
  period = Date.new(2025, 1, 1)...Date.new(2028, 1, 1)
  puts "points available = #{timeline.intervals(:order, responds_to: :points, during: period).join(', ')}"

  Dir.mktmpdir do |dir|
    path = File.join(dir, "timeline.json")
    timeline.save(path)
    restored = timeline.schema.load_timeline(path)
    puts "restored points = #{restored.reason(at: date - 1)[:order].points}"
  end
end
