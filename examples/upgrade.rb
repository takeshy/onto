# frozen_string_literal: true

require "onto"

module UpgradeDemo
  def self.catalog(release, include_narrower:)
    Onto.define(prefix: "https://example.org/upgrade#") do
      version release

      concept :Product do
        property :category, vocabulary: :Menu, domain: :Product
      end

      concept :CoffeeProduct do
        sub_class_of :Product
        equivalent_to has_value(:category, :Coffee, include_narrower: include_narrower)

        def coffee_label = "コーヒー商品"
      end

      vocabulary :Menu do
        term :Coffee
        term(:Latte) { broader :Coffee }
      end
    end
  end

  V1 = catalog("1", include_narrower: false)
  V2 = catalog("2", include_narrower: true)

  def self.sample
    world = V1.new_world
    world.individual(:latte).category = :Latte
    world.reason
  end
end

if $PROGRAM_NAME == __FILE__
  original = UpgradeDemo.sample
  comparison = UpgradeDemo::V1.diff(UpgradeDemo::V2)
  puts comparison.explain
  puts "旧 JSON との保存互換性  #{comparison.storage_compatible?}"
  preview = comparison.preview(original)
  puts preview.explain
  if preview.success?
    puts "新版の表示  #{preview.snapshot[:latte].coffee_label}"
    puts "旧版で coffee_label を使えるか  #{original[:latte].respond_to?(:coffee_label)}"
  end
end
