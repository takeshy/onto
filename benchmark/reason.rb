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

  def measure(label, world, type, expected, repeats)
    samples = []
    allocations = []
    (repeats + 1).times do |i|
      GC.start
      count = GC.stat(:total_allocated_objects)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      snapshot = world.reason
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      allocated = GC.stat(:total_allocated_objects) - count
      raise "unexpected #{type} count" unless snapshot.instances_of(type).size == expected
      next if i.zero?

      samples << elapsed * 1000
      allocations << allocated
    end
    puts format("%-18s %10.2f ms %12d objects", label, samples.sort[repeats / 2], allocations.sort[repeats / 2])
  end

  def run(size, repeats)
    raise ArgumentError, "個体数は正の整数、反復回数は正の奇数を指定してください" unless
      size.positive? && repeats.positive? && repeats.odd?

    puts "#{RUBY_DESCRIPTION}  n=#{size}  median of #{repeats}"
    measure("seed last", chain(size, reverse: false), :Reachable, size, repeats)
    measure("seed first", chain(size, reverse: true), :Reachable, size, repeats)
    measure("catalog", catalog(size), :CoffeeProduct, size, repeats)
  end
end

if $PROGRAM_NAME == __FILE__
  ReasonBenchmark.run(Integer(ARGV.fetch(0, "500")), Integer(ARGV.fetch(1, "5")))
end
