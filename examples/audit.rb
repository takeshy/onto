# frozen_string_literal: true

require_relative "provenance"
require_relative "shop"
require "tmpdir"

if $PROGRAM_NAME == __FILE__
  cafe = ProvenanceDemo.new_world
  cafe.source(:farm, name: "Farm")
  cafe[:milk].assert_type!(:PlantBased, source: :farm)
  s = cafe.reason
  puts "proofs = #{s.proofs(:latte, :DairyFree).map(&:sources).inspect}"
  puts "essential = #{s.essential_sources(:latte, :DairyFree).inspect}"
  impact = s.without_source(:farm)
  puts "badge sources = #{impact.diff[:latte].changed_method_sources[:allergy_badge].inspect}"
  puts "badge retained = #{impact.snapshot[:latte].respond_to?(:allergy_badge)}"

  shop = ShopDemo.world
  result = shop.transaction(validate: ShopDemo::Checkout, strict_methods: true) do |w|
    w.source(:registry, name: "Registry")
    w.source(:staff, name: "Staff")
    w[:aya].assert_type!(:Member, source: :registry)
    w[:order].pickup = "12:00"
  end
  abort "Checkout failed" unless result.committed?
  failed = shop.transaction(validate: ShopDemo::Checkout) { |w| w[:order].pickup = nil }
  puts "rejected = #{failed.violations.map(&:property).inspect}"
  shop.assert_not_type!(:aya, :Member, source: :staff)
  report = shop.repairs(baseline: result.snapshot, validate: ShopDemo::Checkout,
                        protect_sources: [:registry], prefer_retracting: [:staff])
  choice = report.candidates.first
  puts choice.explain
  # 候補の検討中に別の編集が入った場合は、価格を残して矛盾を修正する。
  shop[:coffee].price = 650
  stale = report.apply_to(shop, choice)
  puts "stale repair rejected = #{stale.stale?}"
  puts "input price change = #{stale.input_diff[:coffee].changed_properties[:price].inspect}"
  check = report.recheck(shop, choice)
  puts check.explain
  abort "Review another repair" unless check.matched? && check.candidate.violations.empty?
  fixed = check.apply_to(shop, strict_methods: true)
  abort "Repair failed" unless fixed.committed?
  puts "restored points = #{shop.reason[:order].points}"
  puts "retained price = #{shop[:coffee].price}"

  proposed = shop.dup
  proposed[:coffee].price = 700
  price_change = Dir.mktmpdir do |dir|
    path = File.join(dir, "price-change.json")
    shop.fact_diff(proposed).save(path)
    ShopDemo::Shop.load_fact_diff(path)
  end
  updated = price_change.apply_to(shop, validate: ShopDemo::Checkout)
  abort "Price update failed" unless updated.committed?
  restored = price_change.reverse.apply_to(shop, validate: ShopDemo::Checkout)
  abort "Undo failed" unless restored.committed?
  puts "price after update and undo = #{updated.snapshot[:coffee].price} -> #{shop[:coffee].price}"
end
