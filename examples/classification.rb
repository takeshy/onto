# frozen_string_literal: true

require "onto"

module ClassificationDemo
  Menu = Onto.define(prefix: "https://example.org/classification#") do
    concept :Product do
      property :price, type: :integer, functional: true, domain: :Product
      property :label, type: :string
    end

    concept :Priced do
      equivalent_to data_exact_cardinality(:price, 1)
      def price_tag = "#{price} 円"
    end
    concept(:Cheap) { equivalent_to data_some_values_from(:price, lt: 500) }
    concept(:Budget) { equivalent_to data_some_values_from(:price, lte: 499) }
    concept(:LunchOffer) { equivalent_to data_some_values_from(:price, gte: 300, lt: 500) }
    concept(:SetLunch) do
      sub_class_of :Product
      sub_class_of :LunchOffer
    end
    concept(:Impossible) do
      sub_class_of data_all_values_from(:price, lt: 500)
      sub_class_of data_some_values_from(:price, gte: 500)
    end
    concept(:Multilingual) { equivalent_to data_min_cardinality(:label, 2) }
    concept(:SingleLabel) { equivalent_to data_max_cardinality(:label, 1) }
  end
end

if $PROGRAM_NAME == __FILE__
  schema = ClassificationDemo::Menu
  if ARGV.first == "--turtle"
    puts schema.inferred_axioms_to_turtle
    exit
  end
  world = schema.new_world
  world.individual(:coffee).price = 480
  puts world.reason[:coffee].price_tag
  puts schema.explain_subsumption(:LunchOffer, :Cheap)
  puts schema.explain_unsatisfiable(:Impossible)
  puts schema.explain_equivalence(:Cheap, :Budget)
  schema.redundant_axioms.each { |issue| puts "#{issue.concept} -> #{issue.target}  #{issue.explain}" }
end
