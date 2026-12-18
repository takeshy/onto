# frozen_string_literal: true

require_relative "shop"

base = ShopDemo.world
base[:order].pickup = "12:00"
before = base.reason

# すでに特典を付けた注文と、新たに特典の対象になった注文を検査する。
reward = Onto.contract(base.schema) do
  each_instance_of :Reward, baseline: before do
    entails :Order
    responds_to :points, provided_by: :Reward
  end
  entails_value :order, :buyer, :aya
  unknown_value :order, :items, :milk
end

local, remote = base.dup, base.dup
local[:coffee].price = 650
remote[:coffee].price = 700
remote[:order].pickup = "13:00"
proposal = base.merge(local, remote, ensure_contract: reward, validate: ShopDemo::Checkout)
resolved = proposal.resolve do |conflict|
  :local if conflict.path == %w[value coffee price]
end
raise resolved.explain unless resolved.success?
raise "merge rejected" unless resolved.apply_to(local).committed?

puts "price = #{local[:coffee].price}, pickup = #{local[:order].pickup}"

# 会員情報を欠く別の入力を検査する。型を追加する仮説は許可したものだけを試す。
incoming = local.dup
incoming[:aya].retract_type!(:Member)
report = incoming.repairs_for(reward, add: [[:type, :aya, :Member]], retract: [],
                             validate: ShopDemo::Checkout, baseline: incoming.reason)
puts report.violations.map(&:message)
candidate = report.candidates.fetch(0)
puts candidate.explain
raise "unexpected edit" if incoming.reason[:order].respond_to?(:points)

# 実際の利用時は、会員であることを確認してから適用する。
applied = report.apply_to(incoming, candidate)
raise "repair rejected" unless applied.committed?

puts "restored points = #{applied.snapshot[:order].points}"
