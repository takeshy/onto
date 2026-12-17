# frozen_string_literal: true

require "onto"

module CatalogDemo
  Catalog = Onto.define(prefix: "https://example.org/catalog#") do
    concept :CoffeeProduct do
      sub_class_of :Product
      equivalent_to has_value(:category, :Coffee, include_narrower: true)

      def coffee_label = "コーヒー商品"
    end

    concept :Product do
      property :category, vocabulary: :MenuTerms, domain: :Product
      property :made_by, domain: :Product, range: :Supplier
    end
    concept :Drink do
      sub_class_of :Product
    end
    concept :Supplier do
      def supplier_label = "仕入先 #{id}"
    end

    vocabulary :MenuTerms do
      title "メニュー用語集"
      term :Latte, code: "C01" do
        pref_label "カフェラテ", lang: :ja
        broader :Coffee
      end
      term :Coffee, code: "C00" do
        pref_label "コーヒー", lang: :ja
        pref_label "Coffee", lang: :en
        alt_label "珈琲", lang: :ja
        definition "コーヒー豆を抽出した飲料", lang: :ja
        broader :Beverage
        related :Roasting
        exact_match :Vendor, :Coffee
      end
      term(:Beverage) { pref_label "飲料", lang: :ja }
      term(:Roasting) { pref_label "焙煎", lang: :ja }
      term :OldCoffee, deprecated: true, replaced_by: :Coffee
    end

    vocabulary :Vendor do
      term(:Coffee) { pref_label "レギュラーコーヒー", lang: :ja }
      term(:MilkCoffee) { close_match :MenuTerms, :Latte }
    end
  end

  Profile = Onto.profile(Catalog) do
    target :Product do
      required :category
      current_terms :category
    end
  end

  def self.new_world
    world = Catalog.new_world
    world.individual(:latte) do |record|
      record.category = :Latte
      record.made_by = :cafe
    end
    world.individual(:cafe)
    world
  end
end

if $PROGRAM_NAME == __FILE__
  schema = CatalogDemo::Catalog
  terms = schema.vocabulary(:MenuTerms)
  snapshot = CatalogDemo.new_world.reason
  case ARGV.first
  when "--turtle" then puts snapshot.to_turtle
  when "--shacl" then puts CatalogDemo::Profile.to_shacl(snapshot: snapshot)
  when "--mermaid" then puts schema.taxonomy_to_mermaid
  when "--replace"
    world = CatalogDemo.new_world
    world[:latte].category = :OldCoffee
    before = world.reason
    report = CatalogDemo::Profile.validate(before)
    report.violations.each { |issue| puts ":#{issue.id}  #{issue.message}" }
    updated = world.with_term_replacements
    after = updated.reason
    puts before.diff(after).explain
    puts "置換後の検証結果  #{CatalogDemo::Profile.validate(after).valid?}"
    puts "元の分類語  #{world[:latte].category}"
    puts "置換後のラベル  #{after[:latte].coffee_label}"
  else
    puts "珈琲の優先語  #{terms.lookup("珈琲").first.label(:ja)}"
    puts "上位語  #{terms.by_code("C01").ancestors.map { |t| t.label(:ja) }.join(' → ')}"
    puts "関連語  #{terms[:Coffee].related.first.label(:ja)}"
    puts "該当商品  #{snapshot.subjects(:category, :Latte).map(&:id).join(', ')}"
    puts "コーヒーと下位語の商品  #{snapshot.subjects(:category, :Coffee, include_narrower: true).map(&:id).join(', ')}"
    puts snapshot.explain_method(:latte, :coffee_label)
    puts snapshot[:latte].made_by.supplier_label
    puts snapshot.explain(:cafe, :Supplier)
    puts "検証結果  #{CatalogDemo::Profile.validate(snapshot).valid?}"
  end
end
