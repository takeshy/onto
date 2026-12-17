# frozen_string_literal: true

require_relative "cafe"

module ProvenanceDemo
  def self.new_world
    world = CafeDemo::CafeOntology.new_world
    world.source(:supplier, name: "原材料メーカー", url: "https://example.org/ingredients")
    world.source(:menu, name: "レシピ台帳")
    world.individual(:milk, type: :Ingredient).assert_not_type!(:Dairy, source: :supplier)
    world.individual(:latte, type: :Drink) do |drink|
      drink.set!(:ingredients, [:milk], source: :menu)
      drink.close_property!(:ingredients, source: :menu)
    end
    world
  end
end

if $PROGRAM_NAME == __FILE__
  snapshot = ProvenanceDemo.new_world.reason
  puts snapshot[:latte].allergy_badge
  puts snapshot.explain(:latte, :DairyFree)
  puts snapshot.method_evidence(:latte, :allergy_badge).sources.inspect
  trial = snapshot.what_if { |w| w.retract_not_type!(:milk, :Dairy) }
  puts trial.explain
end
