# frozen_string_literal: true

module Onto
  # 旧定義から新定義への方向で比較する。データ依存の影響は preview で検査する。
  class SchemaDiff
    Change = Data.define(:path, :kind, :impact, :before, :after) do
      def explain
        label = { storage: "保存互換性", reasoning: "推論", api: "Ruby API", metadata: "メタデータ" }
        description = case kind
                      when :added then "追加"
                      when :removed then "削除"
                      else "#{describe(before)} → #{describe(after)}"
                      end
        "[#{label.fetch(impact)}] #{path.join('.')}  #{description}"
      end

      private

      def describe(value)
        case path
        in [:concept, _, :annotations] | [:vocabulary, _, :term, _, :annotations]
          value.map { |entry| "#{entry.kind}(#{entry.lang || '言語なし'}) #{entry.text.inspect}" }.join(", ")
        in [:concept, _, :axioms | :restrictions]
          return "定義なし" if value.empty?

          value.map do |key|
            name, *args = key
            "#{name}(#{args.map(&:inspect).join(', ')})"
          end.join(" AND ")
        else
          value.inspect
        end
      end
    end

    attr_reader :before, :after, :changes, :storage_changes

    def semantic_diff = before.semantic_diff(after)

    def initialize(before, after)
      unless before.is_a?(SchemaMethods) && after.is_a?(SchemaMethods)
        raise ArgumentError, "比較には Onto.define で定義したスキーマが必要です"
      end

      @before, @after = before, after
      @changes = []
      compare([:prefix], :storage, before.prefix, after.prefix)
      compare([:version], :storage, before.version, after.version)
      compare([:title], :metadata, before.title, after.title)
      compare([:disjoint_pairs], :reasoning, before.disjoint_pairs.sort.freeze, after.disjoint_pairs.sort.freeze)
      compare([:disjoint_property_pairs], :reasoning, before.disjoint_property_pairs.sort.freeze,
              after.disjoint_property_pairs.sort.freeze)
      compare([:property_chains], :reasoning, before.property_chains, after.property_chains)
      members([:concept], before.concepts, after.concepts, :reasoning, :storage) do |path, left, right|
        compare_concept(path, left, right)
      end
      members([:property], before.properties, after.properties, :api, :storage) do |path, left, right|
        compare_property(path, left, right)
      end
      members([:vocabulary], before.vocabularies, after.vocabularies, :metadata, :storage) do |path, left, right|
        compare(path + [:title], :metadata, left.title, right.title)
        members(path + [:term], left.terms, right.terms, :metadata, :storage) do |key, old_term, new_term|
          compare_term(key, old_term, new_term)
        end
      end
      @changes.freeze
      @storage_changes = changes.select { |change| change.impact == :storage }.freeze
      freeze
    end

    def empty?
      changes.empty?
    end

    def storage_compatible?
      storage_changes.empty?
    end

    def preview(snapshot, ensure_contract: nil)
      SchemaPreview.new(self, snapshot, ensure_contract: ensure_contract)
    end

    def explain
      changes.map(&:explain).join("\n")
    end

    private

    # 追加・削除された定義は名前で一度だけ報告し、両側にある定義だけ内訳を比較する。
    def members(path, left, right, addition, removal)
      (left.keys | right.keys).sort.each do |name|
        key = (path + [name]).freeze
        if !left.key?(name)
          @changes << Change.new(key, :added, addition, nil, name)
        elsif !right.key?(name)
          @changes << Change.new(key, :removed, removal, name, nil)
        else
          yield key, left.fetch(name), right.fetch(name)
        end
      end
    end

    def compare(path, impact, left, right)
      return if left == right

      @changes << Change.new(path.freeze, :changed, impact, left, right)
    end

    def compare_concept(path, left, right)
      # 親の順序は Ruby のメソッド探索順に影響する。公理の論理積は順不同。
      compare(path + [:parents], :reasoning, left.parents, right.parents)
      compare(path + [:axioms], :reasoning, axioms(left.axioms), axioms(right.axioms))
      compare(path + [:restrictions], :reasoning, axioms(left.restrictions), axioms(right.restrictions))
      compare(path + [:keys], :reasoning, left.keys, right.keys)
      compare(path + [:annotations], :metadata, annotations(left), annotations(right))
      compare(path + [:properties], :api, left.properties.sort.freeze, right.properties.sort.freeze)
      members(path + [:method], methods_of(left), methods_of(right), :api, :api) do |key, old_args, new_args|
        compare(key, :api, old_args, new_args)
      end
    end

    def axioms(rules)
      rules.map do |axiom|
        if axiom.respond_to?(:schema_key)
          axiom.schema_key
        else
          [axiom.class.name, axiom.to_turtle_expr.freeze].freeze
        end
      end.uniq.sort_by(&:inspect).freeze
    end

    def annotations(meta)
      meta.annotations.sort_by { |a| [a.kind, a.lang.to_s, a.text] }.freeze
    end

    def methods_of(meta)
      meta.mod.public_instance_methods.to_h do |name|
        [name, meta.mod.instance_method(name).parameters.each(&:freeze).freeze]
      end
    end

    def compare_property(path, left, right)
      compare(path + [:type], :storage, left.type, right.type)
      compare(path + [:vocabulary], :storage, left.vocabulary, right.vocabulary)
      compare(path + [:multiple], right.multiple == false ? :storage : :api, left.multiple, right.multiple)
      compare(path + [:inverse_of], :reasoning, before.inverses[left.name], after.inverses[right.name])
      %i[domain range transitive symmetric super_properties functional inverse_functional
         reflexive irreflexive asymmetric].each do |field|
        compare(path + [field], :reasoning, left.public_send(field), right.public_send(field))
      end
    end

    def compare_term(path, left, right)
      compare(path + [:annotations], :metadata, annotations(left), annotations(right))
      compare(path + [:code], :metadata, left.code, right.code)
      compare(path + [:deprecated], :metadata, left.deprecated?, right.deprecated?)
      compare(path + [:replaced_by], :metadata, left.replaced_by&.name, right.replaced_by&.name)
      %i[broader related exact_matches close_matches].each do |field|
        impact = field == :broader ? :reasoning : :metadata
        compare(path + [field], impact, links(left, field), links(right, field))
      end
    end

    def links(term, field)
      term.public_send(field).map { |other| [other.vocabulary.name, other.name].freeze }.sort.freeze
    end
  end
end
