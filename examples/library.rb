# frozen_string_literal: true

require "onto"

module LibraryDemo
  Library = Onto.define(prefix: "https://example.org/library#") do
    concept :Collection do
      property :items, multiple: true
    end

    concept :BookList do
      sub_class_of :Collection
      equivalent_to all_values_from(:items, is_a: :Book)
    end

    concept :HasBook do
      sub_class_of :Collection
      equivalent_to some_values_from(:items, is_a: :Book)
    end

    concept :Book do
      disjoint_with :Film
      property :title, type: :string

      def citation = "『#{title}』"
    end

    concept :Film
  end

  def self.new_world
    world = Library.new_world
    world.individual(:featured, type: :Collection) do |list|
      list.items = [:work]
      list.close_property!(:items)
    end
    world.individual(:work).title = "銀河鉄道の夜"
    world.individual(:books, type: :BookList).items = [:work]
    world
  end
end

if $PROGRAM_NAME == __FILE__
  world = LibraryDemo.new_world
  before = world.reason
  puts before[:work].citation
  puts before.explain(:featured, :BookList)

  world[:books].items = []
  after = world.reason
  puts after.explain_not(:featured, :BookList)
  puts "書籍が存在するといえるか  #{after[:books].is_a?(LibraryDemo::Library::HasBook)}"
  puts "変更後の引用メソッド  #{after[:work].respond_to?(:citation)}"
  puts "変更前の引用  #{before[:work].citation}"
end
