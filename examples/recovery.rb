# frozen_string_literal: true

require_relative "shop"

shop = ShopDemo.world
shop.source(:members, name: "会員台帳")
shop.source(:counter, name: "受付票")
shop[:aya].retract_type!(:Member)
contract = Onto.contract(shop.schema) do
  responds_to :order, :points, provided_by: :Reward
end

membership = [:type, :aya, :Member]
pickup = [:value, :order, :pickup, "12:30"]
options = { add: [membership, pickup], retract: [], validate: ShopDemo::Checkout, require_valid: true }

# 一つの編集では契約と受取時刻の検査を同時に満たせない。
limited = shop.repairs_for(contract, **options, max_changes: 1)
puts limited.explain_failure

report = shop.repairs_for(contract, **options, max_changes: 2)
candidate = report.candidates.fetch(0)
puts candidate.explain
p report.diagnostics.inference_counts

# 台帳と受付票をそれぞれ確認した後に適用する。
sources = { membership => :members, pickup => :counter }
result = report.apply_to(shop, candidate, confirmed_by: sources)
raise "repair failed" unless result.committed?

puts "confirmed order = #{shop[:order].pickup}, #{result.snapshot[:order].points}"
p result.snapshot.method_evidence(:order, :points).sources

# 新版では持ち帰り特典のメソッドが優先される。元の契約を使って検出する。
updated = Onto.define(prefix: shop.schema.prefix) do
  version "2"
  import ShopDemo::Orders
  concept :TakeoutReward do
    sub_class_of :Reward
    equivalent_to has_value(:takeout, true)
    def points = 15
  end
end
preview = shop.schema.diff(updated).preview(result.snapshot, ensure_contract: contract)
puts preview.explain
raise "unexpected regression result" unless preview.contract_violations.map(&:value) == [:TakeoutReward]

puts "points before and after = #{preview.before[:order].points} -> #{preview.after[:order].points}"
