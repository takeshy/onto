# frozen_string_literal: true

require "onto"
require "tmpdir"

module SchemaGuardDemo
  def self.catalog(limit)
    Onto.define(prefix: "https://example.org/menu#") do
      concept :Product do
        property :price, type: :integer, multiple: false
      end
      concept :Cheap do
        sub_class_of :Product
        equivalent_to data_some_values_from(:price, lt: limit)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  original = SchemaGuardDemo.catalog(500)
  revised = SchemaGuardDemo.catalog(400)
  world = original.new_world
  world.individual(:latte, type: :Product).price = 450

  Dir.mktmpdir do |dir|
    path = world.save(File.join(dir, "menu.json"))
    change = original.diff(revised)
    puts "直接読み込み可能  #{change.directly_loadable?}"
    before = original.load_world(path).reason
    preview = change.preview(before)
    abort preview.explain unless preview.success?

    puts preview.explain
    migrated = preview.snapshot.save(File.join(dir, "revised.json"))
    after = revised.load_world(migrated).reason
    puts "Cheap: #{before.classify(:latte, :Cheap)} -> #{after.classify(:latte, :Cheap)}"
  end
end
