# frozen_string_literal: true

require_relative "cafe"

module CafeSpec
  def self.run
    Onto.spec(CafeDemo::CafeOntology) do
      scenario "乳製品を含まないという仕入先の確認" do
        individual(:milk, type: :Ingredient).assert_not_type!(:Dairy)
        individual(:latte, type: :Drink) do |d|
          d.ingredients = [:milk]
          d.close_property!(:ingredients)
        end
        refutes :milk, :Dairy
        entails :latte, :DairyFree
        responds_to :latte, :allergy_badge
      end

      scenario "仕入先からの回答待ち" do
        individual(:milk, type: :Ingredient)
        unknown :milk, :Dairy
      end

      scenario "乳製品の登録と非所属の衝突" do
        individual(:milk, type: :Dairy)
        world.assert_not_type!(:milk, :Dairy)
        inconsistent
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  result = CafeSpec.run
  puts "#{result.scenarios} scenarios, #{result.assertions} assertions"
end
