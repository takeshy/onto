# frozen_string_literal: true

require "open3"
require "rubygems/package"
require "tmpdir"
require_relative "../lib/onto/version"

# Bundler の開発環境やソースの lib/ を参照せず、配布物だけで動かす。
path = File.expand_path("../pkg/onto-#{Onto::VERSION}.gem", __dir__)
package = Gem::Package.new(path)
package.verify
abort "Wrong gem version" unless package.spec.version.to_s == Onto::VERSION
missing = Dir.chdir(File.expand_path("..", __dir__)) do
  Dir["lib/**/*.rb", "examples/**/*.rb", "guides/*.md"] + %w[API.md README.md MANUAL.md LICENSE] - package.spec.files
end
abort "Missing files: #{missing.join(', ')}" unless missing.empty?

Dir.mktmpdir("onto-gem-") do |dir|
  env = { "GEM_HOME" => dir, "GEM_PATH" => dir, "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil }
  run = lambda do |*args|
    out, err, status = Open3.capture3(env, RbConfig.ruby, *args, chdir: dir)
    abort "#{out}\n#{err}" unless status.success?
    out
  end

  puts run.call("-S", "gem", "install", "--norc", "--no-document", "--install-dir", dir, path)
  abort "Wrong installation" unless run.call("-ronto", "-e", 'print Onto::VERSION') == Onto::VERSION
  smoke = <<~'RUBY'
    require "onto"
    spec = Gem.loaded_specs.fetch("onto")
    abort "Loaded another gem" unless File.identical?(spec.base_dir, ENV.fetch("GEM_HOME"))
    require File.join(spec.full_gem_path, "examples", "cafe")
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    before = world.reason
    before.save("cafe.json")
    copy = CafeDemo::CafeOntology.load_world("cafe.json")
    abort unless before.diff(copy.reason).empty?
    abort unless before.instances_of(:DairyFree).map(&:id) == [:oat_latte]
    copy[:oat_latte].ingredients = [:espresso, :cow_milk]
    after = copy.reason
    abort if after[:oat_latte].respond_to?(:allergy_badge)
    abort unless before[:oat_latte].respond_to?(:allergy_badge)
    world.fact_diff(copy).save("menu-change.json")
    abort if Gem.loaded_specs.key?("rdf-turtle") || Gem.loaded_specs.key?("sparql")
  RUBY
  run.call("-e", smoke)

  # 別プロセスで同じスキーマを定義し直し、保存した入力差分を適用・取り消しする。
  run.call("-e", <<~'RUBY')
    require "onto"
    require File.join(Gem.loaded_specs.fetch("onto").full_gem_path, "examples", "cafe")
    schema = CafeDemo::CafeOntology
    target = schema.load_world("cafe.json")
    change = schema.load_fact_diff("menu-change.json")
    applied = change.apply_to(target, validate: CafeDemo::MenuProfile)
    abort unless applied.committed? && !applied.snapshot[:oat_latte].respond_to?(:allergy_badge)
    undone = change.reverse.apply_to(target, validate: CafeDemo::MenuProfile)
    abort unless undone.committed? && undone.snapshot[:oat_latte].respond_to?(:allergy_badge)
    abort unless target.same_facts?(schema.load_world("cafe.json"))
  RUBY

  examples = File.join(dir, "gems", package.spec.full_name, "examples")
  [
    ["cafe", "--turtle", "owl:someValuesFrom"],
    ["cafe", "--mermaid", '==>|"inferred"| c_DairyFree'],
    ["cafe", "--shacl", "sh:targetClass :Drink"],
    ["cafe_spec", nil, "3 scenarios, 5 assertions"],
    ["provenance", nil, "[:menu, :supplier]"],
    ["combinations", nil, "special"],
    ["shop", nil, "valid = true"],
    ["timeline", nil, "after = 650, unknown, false"],
    ["timeline", "--turtle", "time:inXSDDate"],
    ["timeline", nil, "points available = 2026-01-01...2027-01-01"],
    ["classification", nil, "SetLunch -> Product"],
    ["forced_values", nil, "[499, 500]"],
    ["party_set", nil, ":free"],
    ["menu_bounds", nil, ":pour"],
    ["gift_set", nil, ":entailed"],
    ["drink_offer", nil, ":entailed"],
    ["classification", "--turtle", ":Budget owl:equivalentClass :Cheap"],
    ["semantic_diff", nil, ":Cheap owl:disjointWith :Expensive"],
    ["revision", nil, "merged order = 650, 13:00, 10"],
    ["guarantees", nil, "restored points = 10"],
    ["recovery", nil, "points before and after = 10 -> 15"],
    ["audit", nil, "retained price = 650"],
    ["audit", nil, "input price change = [500, 650]"],
    ["audit", nil, "price after update and undo = 700 -> 650"],
    ["library", nil, "BookList"],
    ["latte", nil, "house_shot"],
    ["origins", nil, "derived_from"],
    ["orders", nil, "PairOrder"],
    ["accounts", nil, "MemberOrder"],
    ["sets", nil, "DrinkPair"],
    ["prices", nil, "Cheap"],
    ["service", nil, "Takeaway"],
    ["tasting", nil, "HasDrinkChoice"],
    ["flights", nil, "BrewPair"],
    ["roasts", nil, "LocalOrder"],
    ["pantry", nil, "PlantOption"],
    ["bundles", nil, "PairOrder"],
    ["review", nil, "NeedsReview"],
    ["conflicts", nil, "latte  requirement"],
    ["conflicts", "--mermaid", "e0 --> e1"],
    ["picks", nil, "Pick"],
    ["trays", nil, "DoubleShotTray"],
    ["members", nil, "inverse_functional"],
    ["shifts", nil, "refuted"],
    ["offers", nil, "CouponOffer"],
    ["regions", nil, "InsideCountry"],
    ["catalog", "--replace", "coffee_label"],
    ["schema_guard", nil, "Cheap: entailed -> unknown"],
    ["upgrade", nil, "CoffeeProduct"]
  ].each do |name, option, expected|
    output = run.call(File.join(examples, "#{name}.rb"), *Array(option))
    abort "Unexpected output from #{name}: #{output}" unless output.include?(expected)
  end
  puts "#{package.spec.full_name}: installed gem checks passed"
end
