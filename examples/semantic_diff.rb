# frozen_string_literal: true

require "onto"

module SemanticDemo
  def self.menu(single_price:, threshold:)
    Onto.define(prefix: "https://example.org/menu#") do
      concept(:Product) { property :price, type: :integer, functional: single_price }
      concept(:Cheap) { equivalent_to data_some_values_from(:price, lt: 500) }
      concept(:Expensive) { equivalent_to data_some_values_from(:price, gte: 500) }
      concept(:Budget) { equivalent_to data_some_values_from(:price, lt: threshold) }
      concept(:TwoPrices) { sub_class_of data_min_cardinality(:price, 2) }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  before = SemanticDemo.menu(single_price: false, threshold: 450)
  after = SemanticDemo.menu(single_price: true, threshold: 500)
  puts before.semantic_diff(after).explain
  puts after.explain_disjointness(:Cheap, :Expensive)
  puts after.inferred_axioms_to_turtle
end
