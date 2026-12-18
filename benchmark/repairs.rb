# frozen_string_literal: true

require "benchmark"
require "onto"

# 関係のない個体を先に並べ、最初の一案までの試行回数を比較する。
schema = Onto.define(prefix: "urn:repair-benchmark:") do
  concept :Member
  concept :Order do
    property :buyer
  end
  concept :Reward do
    sub_class_of :Order
    equivalent_to some_values_from(:buyer, is_a: :Member)
    def points = 10
  end
end
world = schema.new_world
ids = Array.new(Integer(ENV.fetch("N", "100"))) { |i| :"customer_#{i}" } << :aya
ids.each { |id| world.individual(id) }
world.individual(:order, type: :Order).buyer = :aya
contract = Onto.contract(schema) { responds_to :order, :points }
add = ids.map { |id| [:type, id, :Member] }

attempts = 0
reference = nil
full = Benchmark.realtime do
  reference = ids.find do |id|
    attempts += 1
    draft = world.dup
    draft[id].assert_type!(:Member)
    contract.validate(draft.reason).valid?
  end
end
report = nil
prioritized = Benchmark.realtime do
  report = world.repairs_for(contract, add: add, retract: [], limit: 1, max_trials: ids.size)
end
raise "different repair" unless report.candidates.fetch(0).edits.fetch(0).id == reference

puts "first match = #{reference}"
puts format("input order, full reasoning   %d trials  %.2f ms", attempts, full * 1000)
puts format("repairs_for, limit: 1         %d trials  %.2f ms", report.trials, prioritized * 1000)
p report.diagnostics.inference_counts
