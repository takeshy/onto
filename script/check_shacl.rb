# frozen_string_literal: true

require "open3"
require_relative "../examples/shop"

profile = Onto.profile(ShopDemo::Shop) do
  target :Order do
    min_count :items, 1
    max_count :items, 2
    pattern :code, /\A[A-Z][0-9]+\z/i
    max_length :code, 5
    min_length :code, 2
    required_if :pickup, takeout: false
  end
  target(:Product) { max_value :price, 500 }
end

rows = []
[false, true].product([nil, "12:00"], [[], [:coffee, :coffee], [:coffee, :a, :b]],
                      %w[a1 X A12345 !1], [500, 501]).each do |flag, pickup, items, code, price|
  world = ShopDemo.world
  order = world[:order]
  order.takeout = flag
  order.pickup = pickup
  order.items = items
  order.code = code
  world[:coffee].price = price
  snapshot = world.reason
  valid = profile.validate(snapshot).valid?
  rows << [snapshot.to_turtle, profile.to_shacl, valid]
  rows << [snapshot.facts_to_turtle, profile.to_shacl(snapshot: snapshot), valid]
end

validator = <<~PYTHON
  import json, sys
  from pyshacl import validate
  from rdflib import Graph

  rows = json.load(sys.stdin.buffer)
  failures = []
  for i, (data, shapes, expected) in enumerate(rows):
      actual, _, report = validate(Graph().parse(data=data, format="turtle"),
                                   shacl_graph=Graph().parse(data=shapes, format="turtle"))
      if actual != expected:
          failures.append((i, expected, report))
  print(f"pySHACL cases={len(rows)} mismatches={len(failures)}")
  if failures:
      sys.exit(str(failures[0]))
PYTHON
output, status = Open3.capture2e(ENV.fetch("PYTHON", "python"), "-c", validator, stdin_data: JSON.generate(rows))
puts output
exit status.success?
