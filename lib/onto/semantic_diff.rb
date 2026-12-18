# frozen_string_literal: true

module Onto
  # 両スキーマで比較できる名前付き概念について、証明された関係の差分を返す。
  class SemanticDiff
    attr_reader :before, :after, :added_concepts, :removed_concepts
    attr_reader :added_subsumptions, :removed_subsumptions, :added_equivalences, :removed_equivalences
    attr_reader :added_disjointness, :removed_disjointness, :newly_unsatisfiable, :no_longer_unsatisfiable

    def initialize(before, after)
      unless before.is_a?(SchemaMethods) && after.is_a?(SchemaMethods) && before.prefix == after.prefix
        raise ArgumentError, "意味の比較には同じ名前空間のスキーマが必要です"
      end

      @before, @after = before, after
      old_names, new_names = before.concepts.keys.sort, after.concepts.keys.sort
      @added_concepts = (new_names - old_names).freeze
      @removed_concepts = (old_names - new_names).freeze
      common = old_names & new_names
      old_empty = before.unsatisfiable_concepts & common
      new_empty = after.unsatisfiable_concepts & common
      @newly_unsatisfiable = (new_empty - old_empty).freeze
      @no_longer_unsatisfiable = (old_empty - new_empty).freeze

      # 空になった概念から全概念への自明な包含や排他性は列挙しない。
      comparable = common - old_empty - new_empty
      old_relations = relations(before.taxonomy, comparable)
      new_relations = relations(after.taxonomy, comparable)
      @added_subsumptions, @added_equivalences, @added_disjointness = subtract(new_relations, old_relations)
      @removed_subsumptions, @removed_equivalences, @removed_disjointness = subtract(old_relations, new_relations)
      freeze
    end

    def empty?
      groups.all? { |_, changes| changes.empty? }
    end

    def explain
      groups.flat_map do |label, changes|
        changes.map do |change|
          terms = Array(change).map { |name| ":#{name}" }
          "#{label}  #{terms.join(' ')}"
        end
      end.join("\n")
    end

    private

    def relations(taxonomy, names)
      subsumptions, equivalences, disjointness = [], [], []
      names.combination(2) do |a, b|
        ab = taxonomy.subsumption(a, b) == :entailed
        ba = taxonomy.subsumption(b, a) == :entailed
        subsumptions << [a, b].freeze if ab
        subsumptions << [b, a].freeze if ba
        equivalences << [a, b].freeze if ab && ba
        disjointness << [a, b].freeze if taxonomy.disjointness(a, b) == :entailed
      end
      [subsumptions.sort, equivalences, disjointness]
    end

    def subtract(left, right)
      left.zip(right).map { |a, b| (a - b).freeze }
    end

    def groups
      { "追加された概念" => added_concepts, "削除された概念" => removed_concepts,
        "新たに所属不能" => newly_unsatisfiable, "所属不能の証明が消失" => no_longer_unsatisfiable,
        "包含を証明（子、親）" => added_subsumptions, "包含の証明が消失（子、親）" => removed_subsumptions,
        "同値を証明" => added_equivalences, "同値の証明が消失" => removed_equivalences,
        "排他性を証明" => added_disjointness, "排他性の証明が消失" => removed_disjointness }
    end
  end
end
