# frozen_string_literal: true

require "onto"
require_relative "../examples/catalog"

module ReasonBenchmark
  Chain = Onto.define(prefix: "https://example.org/bench#") do
    concept(:Node) { property :next_node }
    concept :Reachable do
      sub_class_of :Node
      equivalent_to some_values_from(:next_node, is_a: :Reachable)
    end
  end

  module_function

  def chain(size, reverse:)
    world = Chain.new_world
    ids = Array.new(size) { |i| :"n#{i}" }
    order = reverse ? ids.reverse_each : ids.each
    order.each { |id| world.individual(id, type: :Node) }
    ids.each_cons(2) { |id, target| world[id].next_node = target }
    world[ids.last].assert_type!(:Reachable)
    world
  end

  def catalog(size)
    world = CatalogDemo::Catalog.new_world
    size.times { |i| world.individual(:"item#{i}").category = :Latte }
    world
  end

  # 多数の定義から値で一つを選ぶケースと、無関係な排他ペアが多いケースを分離する。
  def codes(size, width)
    schema = Onto.define(prefix: "https://example.org/codes#") do
      concept(:Item) { property :code, type: :string }
      width.times do |i|
        concept(:"Code#{i}") do
          sub_class_of :Item
          equivalent_to has_value(:code, i.to_s)
        end
      end
    end
    world = schema.new_world
    size.times { |i| world.individual(:"item#{i}", type: :Item).code = (i % width).to_s }
    world
  end

  def exclusions(size, width)
    schema = Onto.define(prefix: "https://example.org/exclusions#") do
      concept(:Item) { property :enabled, type: :boolean }
      concept(:Selected) { equivalent_to has_value(:enabled, true) }
      width.times do |i|
        concept(:"Group#{i}") { disjoint_with :"Other#{i}" }
        concept(:"Other#{i}")
      end
    end
    world = schema.new_world
    size.times { |i| world.individual(:"item#{i}", type: :"Group#{i % width}").enabled = i.even? }
    world
  end

  def measure(label, world, type, expected, repeats, previous: nil)
    samples = []
    allocations = []
    (repeats + 1).times do |i|
      GC.start
      count = GC.stat(:total_allocated_objects)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      snapshot = world.reason(previous: previous)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      allocated = GC.stat(:total_allocated_objects) - count
      raise "unexpected #{type} count" unless snapshot.instances_of(type).size == expected
      yield snapshot if block_given?
      next if i.zero?

      samples << elapsed * 1000
      allocations << allocated
    end
    puts format("%-18s %10.2f ms %12d objects", label, samples.sort[repeats / 2], allocations.sort[repeats / 2])
  end

  def run(size, repeats, width = 100)
    raise ArgumentError, "個体数と定義数は正の整数、反復回数は正の奇数を指定してください" unless
      size.positive? && width.positive? && repeats.positive? && repeats.odd?

    puts "#{RUBY_DESCRIPTION}  n=#{size}  width=#{width}  median of #{repeats}"
    measure("seed last", chain(size, reverse: false), :Reachable, size, repeats)
    measure("seed first", chain(size, reverse: true), :Reachable, size, repeats)
    measure("catalog", catalog(size), :CoffeeProduct, size, repeats)
    measure("codes", codes(size, width), :Code0, (size + width - 1) / width, repeats) do |snapshot|
      size.times do |i|
        raise "unexpected code for item#{i}" unless snapshot[:"item#{i}"].inferred_types == [:"Code#{i % width}"]
      end
    end
    measure("exclusions", exclusions(size, width), :Selected, (size + 1) / 2, repeats)
    items = codes(size, width)
    previous = items.reason
    items[:item0].code = "unlisted"
    expected = (size - 1) / width
    measure("one edit full", items, :Code0, expected, repeats)
    measure("one edit partial", items, :Code0, expected, repeats, previous: previous) do |snapshot|
      raise "unexpected recomputation" unless snapshot.recomputed_ids == [:item0]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  ReasonBenchmark.run(Integer(ARGV.fetch(0, "500")), Integer(ARGV.fetch(1, "5")), Integer(ARGV.fetch(2, "100")))
end
