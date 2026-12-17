# frozen_string_literal: true

require_relative "shop"
require "tmpdir"

shop = ShopDemo.world
shop[:order].pickup = "12:00"
shop[:order].close_property!(:items)
baseline = shop.reason
reward = Onto.contract(shop.schema) do
  entails :order, :Order
  entails :aya, :Member
  responds_to :order, :points
end

shop.assert_not_type!(:order, :Order)
report = shop.repairs(baseline: baseline, validate: ShopDemo::Checkout, ensure_contract: reward,
                      protect_types: { order: [:Order] }, protect_methods: { order: [:points] },
                      protect_facts: [[:type, :aya, :Member]])
choice = report.candidates.fetch(0)
puts choice.explain
raise "repair rejected" unless report.apply_to(shop, choice).committed?

# 商品を撤回すると列挙が開き、ポイントの根拠も失われる。契約違反なら元に戻す。
attempt = shop.transaction(ensure_contract: reward) do |draft|
  draft[:order].retract_value!(:items, :coffee)
  puts "closed after withdrawal = #{draft[:order].closed?(:items)}"
end
puts "withdrawal committed = #{attempt.committed?}"
raise "expected points to be protected" unless attempt.violations.any? { |v| v.rule == :responds_to }

local, remote = shop.dup, shop.dup
local[:coffee].price = 650
remote[:order].pickup = "13:00"
checks = { validate: ShopDemo::Checkout, ensure_contract: reward }
result = shop.merge(local, remote, **checks)
raise result.explain unless result.success?

Dir.mktmpdir do |dir|
  path = File.join(dir, "merged.json")
  result.changes.save(path, compact: true)
  changes = shop.schema.load_fact_diff(path, base: local)
  applied = changes.apply_to(local, **checks)
  raise "merge rejected" unless applied.committed?

  puts "merged order = #{local[:coffee].price}, #{local[:order].pickup}, #{applied.snapshot[:order].points}"
end
