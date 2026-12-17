# frozen_string_literal: true

require "onto"

module ShiftsDemo
  Cafe = Onto.define(prefix: "https://example.org/shifts#") do
    concept :Staff do
      property :assigned, disjoint_with: :unavailable
      property :unavailable
      property :can_cover, reflexive: true
      property :replaces, irreflexive: true
      property :mentors, asymmetric: true
      property :confirmed, type: :boolean
    end
    concept :Opener do
      equivalent_to has_value(:assigned, :morning)

      def duty = "開店準備"
    end
  end

  def self.new_world
    world = Cafe.new_world
    world.individual(:morning)
    world.individual(:aya, type: :Staff).mentors = :kei
    world.individual(:kei, type: :Staff).unavailable = :morning
    world.assert_not!(:aya, :assigned, :morning)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = ShiftsDemo.new_world
  before = world.reason
  puts before.explain_not(:aya, :Opener)
  puts before.explain_not(:kei, :Opener)
  puts before.negative_evidence(:kei, :mentors, :aya).to_text

  world.retract_not!(:aya, :assigned, :morning)
  puts "撤回後  #{world.reason.classify(:aya, :Opener)}"
  world[:aya].assigned = :morning
  puts world.reason[:aya].duty
  puts "変更前  #{before.classify(:aya, :Opener)}"
end
