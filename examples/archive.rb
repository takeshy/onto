# frozen_string_literal: true

require "tmpdir"
require_relative "cafe"

# 実行するには bundle exec ruby -Ilib examples/archive.rb
if $PROGRAM_NAME == __FILE__
  Dir.mktmpdir("onto-cafe") do |dir|
    path = File.join(dir, "cafe.json")
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    before = world.reason
    before.save(path)

    restored = CafeDemo::CafeOntology.load_world(path)
    snapshot = restored.reason
    puts "復元前後の差分  #{snapshot.diff(before).changed_ids.inspect}"
    rows = snapshot.sparql(<<~SPARQL)
      SELECT ?drink ?price WHERE {
        ?drink a :DairyFree ; :price ?price .
      } ORDER BY ?price
    SPARQL
    rows.each { |row| puts "#{row[:drink]}  ¥#{row[:price].object}" }

    query = "ASK { :oat_latte a :DairyFree }"
    puts "明示した事実のみ  #{snapshot.sparql(query, inferred: false)}"
    puts "再推論後  #{snapshot.sparql(query)}"
    restored[:oat_latte].ingredients = [:espresso, :cow_milk]
    puts "牛乳に変更後  #{restored.reason.sparql(query)}"
    puts "変更前のバッジ  #{snapshot[:oat_latte].allergy_badge}"
  end
end
