# frozen_string_literal: true

module Onto
  module SchemaMethods
    attr_reader :prefix, :concepts, :disjoint_pairs, :properties, :inverses, :vocabularies
    attr_reader :property_chains, :disjoint_property_pairs, :definition_index
    attr_reader :fragments

    def fingerprint
      @fingerprint || raise(ArgumentError, "スキーマの識別には拡張公理の schema_key または to_turtle_expr が必要です")
    end

    def init_schema(prefix)
      @prefix = String.new(prefix).freeze
      @concepts, @properties, @ancestors_cache = {}, {}, {}
      @disjoint_pairs = Set.new
      @property_chains = []
      @disjoint_property_pairs = Set.new
      @vocabularies = {}
      @fragments, @importing = {}, []
    end

    # 確定済みの Module を共有せず、合成先ごとに定義を評価し、最後に前方参照を解決する。
    def import(*parts)
      parts.each do |part|
        raise ArgumentError, "Onto.fragment の定義が必要です" unless part.is_a?(Fragment)

        name = part.name
        if @importing.include?(name)
          raise ArgumentError, "循環 import: #{(@importing + [name]).join(' → ')}"
        end
        next if @fragments[name].equal?(part)
        raise ArgumentError, "異なる fragment が同名です: #{name}" if @fragments.key?(name)

        @importing << name
        begin
          part.apply(self)
          @fragments[name] = part
        ensure
          @importing.pop
        end
      end
      self
    end

    def title(value = nil)
      return @title if value.nil?
      raise ArgumentError, "title は合成先で指定してください" unless @importing.empty?

      @title = Annotation.text(value)
    end

    def version(value = nil)
      return @version if value.nil?
      raise ArgumentError, "version は合成先で指定してください" unless @importing.empty?

      @version = Annotation.text(value)
    end

    def lookup(text, lang: nil)
      tag = Annotation.language(lang)
      @concepts.values.filter_map do |meta|
        meta.mod if meta.matches_label?(text, tag)
      end.freeze
    end

    def vocabulary(name, &block)
      return @vocabularies.fetch(name) { raise ArgumentError, "未定義の語彙 :#{name}" } unless block
      raise ArgumentError, "語彙の重複: #{name}" if @vocabularies.key?(name)

      vocab = Vocabulary.new(@prefix, name)
      vocab.instance_eval(&block)
      @vocabularies[name] = vocab
    end

    def property_chain(path, implies:)
      unless path.is_a?(Array) && path.length >= 2
        raise ArgumentError, "property_chain には 2 個以上のプロパティを配列で指定してください"
      end

      @property_chains << [path.map { |p| Onto.name!(p) }.freeze, Onto.name!(implies)].freeze
    end

    def disjoint_properties(*names)
      raise ArgumentError, "排他なプロパティを二つ以上指定してください" if names.size < 2

      names.map { |name| Onto.name!(name) }.combination(2) { |pair| @disjoint_property_pairs.add(pair.sort.freeze) }
    end

    def concept(name, &block)
      raise ArgumentError, "概念の重複: #{name}" if @concepts.key?(name)

      schema = self
      meta = ConceptMeta.new(Onto.name!(name))
      mod = meta.mod
      mod.define_singleton_method(:meta) { meta }
      %i[pref_label alt_label definition].each do |kind|
        mod.define_singleton_method(kind) { |text, lang: nil| meta.annotate(kind, text, lang) }
      end
      mod.define_singleton_method(:sub_class_of) do |parent|
        case parent
        when Axioms::ClassExpression, Axioms::Universal, Axioms::SomeValuesFrom, Axioms::HasValue, Axioms::DataValuesFrom,
             Axioms::MinCardinality, Axioms::MaxCardinality, Axioms::ExactCardinality, Axioms::DataCardinality
          meta.restrictions << parent
        else
          meta.parents << Onto.name!(parent)
        end
      end
      mod.define_singleton_method(:disjoint_with) do |other|
        schema.disjoint_pairs.add([name, Onto.name!(other)].sort.freeze)
      end
      mod.define_singleton_method(:equivalent_to) { |ax| meta.axioms << ax }
      mod.define_singleton_method(:has_key) do |*properties|
        raise ArgumentError, "has_key にプロパティを指定してください" if properties.empty?

        meta.keys << properties.map { |prop| Onto.name!(prop) }
      end
      mod.define_singleton_method(:union_of) { |*names| Axioms::UnionOf.new(*names) }
      mod.define_singleton_method(:intersection_of) { |*parts| Axioms::IntersectionOf.new(*parts) }
      mod.define_singleton_method(:complement_of) { |name| Axioms::ComplementOf.new(name) }
      mod.define_singleton_method(:all_values_from) do |prop, **options|
        case options
        in { is_a: Axioms::ComplementOf => expr, **nil } if expr.name.is_a?(Symbol)
          Axioms::AllValuesFromNot.new(prop, expr.name)
        in { is_a: type, **nil } then Axioms::AllValuesFrom.new(prop, type)
        in { not_a: type, **nil } then Axioms::AllValuesFromNot.new(prop, type)
        else raise ArgumentError, "all_values_from には is_a: または not_a: の一方を指定してください"
        end
      end
      mod.define_singleton_method(:some_values_from) do |prop, is_a:|
        Axioms::SomeValuesFrom.new(prop, is_a)
      end
      mod.define_singleton_method(:data_some_values_from) do |prop, **options|
        Axioms::DataValuesFrom.new(:some, prop, **options)
      end
      mod.define_singleton_method(:data_all_values_from) do |prop, **options|
        Axioms::DataValuesFrom.new(:all, prop, **options)
      end
      %i[min max exact].each do |kind|
        mod.define_singleton_method(:"data_#{kind}_cardinality") do |prop, count|
          Axioms::DataCardinality.new(kind, prop, count)
        end
      end
      mod.define_singleton_method(:has_value) do |prop, value, include_narrower: false|
        Axioms::HasValue.new(prop, value, include_narrower: include_narrower)
      end
      mod.define_singleton_method(:min_cardinality) do |prop, minimum, **options|
        Axioms::MinCardinality.new(prop, minimum, **options)
      end
      mod.define_singleton_method(:max_cardinality) do |prop, maximum, **options|
        Axioms::MaxCardinality.new(prop, maximum, **options)
      end
      mod.define_singleton_method(:exact_cardinality) do |prop, count, **options|
        Axioms::ExactCardinality.new(prop, count, **options)
      end
      mod.define_singleton_method(:property_chain) do |path, implies:|
        schema.property_chain(path, implies: implies)
      end
      mod.define_singleton_method(:property) do |prop, type: :object, multiple: nil, **options|
        spec = Property.new(prop, type, multiple, **options, schema: schema)
        old = schema.properties[prop]
        if old && old.signature != spec.signature
          raise ArgumentError, "プロパティ :#{prop} の宣言が一致しません"
        end
        schema.properties[prop] = spec
        spec.disjoint_properties.each { |other| schema.disjoint_properties(prop, other) }
        define_method(prop) do
          raw = @snapshot.property_value(@id, prop)
          next raw if spec.vocabulary

          if raw.is_a?(Array)
            raw.map { |v| @snapshot.resolve(v) }.freeze
          else
            @snapshot.resolve(raw)
          end
        end
        meta.register_reader(prop)
      end

      mod.module_eval(&block) if block
      @concepts[name] = meta
      const_set(name, mod)
    end

    def property_names
      @properties.keys.to_set.freeze
    end

    def property!(name)
      @properties.fetch(name) { raise ArgumentError, "未定義のプロパティ :#{name}" }
    end

    def object_property!(name)
      prop = property!(name)
      raise ArgumentError, ":#{name} はオブジェクトプロパティではありません" unless prop.object?

      prop
    end

    # 自身と、sub_property_of で到達できるすべての上位プロパティ。
    def super_properties_of(name)
      object_property!(name)
      @super_properties.fetch(name)
    end

    # 宣言だけでは矛盾しない。排他的な上位関係を両方継承すると、許される辺はゼロ。
    def empty_property_proof(name) = @empty_properties[name]

    def finalize!
      @fragments.freeze
      @importing.freeze
      @vocabularies.each_value { |vocab| vocab.link!(self) }
      @vocabularies.each_value(&:finalize!)
      @vocabularies.freeze
      wire_inverses!
      @property_chains = @property_chains.uniq.sort.freeze
      @property_chains.each do |path, result|
        path.each { |prop| object_property!(prop) }
        object_property!(result)
      end
      @concepts.each_key { |name| wire_inheritance!(name, Set.new) }
      @properties.each_value do |spec|
        spec.super_properties.each { |prop| object_property!(prop) }
        vocabulary(spec.vocabulary) if spec.vocabulary
        ancestors_of(spec.domain) if spec.domain
        ancestors_of(spec.range) if spec.range
      end
      wire_property_hierarchy!
      @disjoint_property_pairs.each do |left, right|
        a, b = property!(left), property!(right)
        unless a.type == b.type && a.vocabulary == b.vocabulary
          raise ArgumentError, "排他なプロパティ :#{left} と :#{right} の値の型が一致しません"
        end
      end
      @disjoint_property_pairs.freeze
      @empty_properties = {}
      @super_properties.each do |prop, supers|
        pair = @disjoint_property_pairs.find { |a, b| supers.include?(a) && supers.include?(b) }
        @empty_properties[prop] = Evidence.new(:empty_property, prop, :disjoint_with, pair) if pair
      end
      @empty_properties.freeze
      @ordered_pairs = @disjoint_pairs.to_a.freeze
      @pairs_by_type = {}
      @ordered_pairs.each_with_index do |(a, b), i|
        ancestors_of(a)
        ancestors_of(b)
        (@pairs_by_type[a] ||= []) << i
        (@pairs_by_type[b] ||= []) << i unless a == b
      end
      @pairs_by_type.each_value(&:freeze).freeze
      @concepts.each_value { |meta| meta.finalize!(self) }
      @definition_index = DefinitionIndex.new(@concepts.values, @properties)
      @descendants = {}
      @ancestors_cache.each do |child, ancestors|
        ancestors.each { |parent| (@descendants[parent] ||= []) << child unless child == parent }
      end
      @descendants.each_value { |names| names.sort!.freeze }.freeze
      @ancestors_cache.freeze
      @concepts.freeze
      @properties.freeze
      @disjoint_pairs.freeze
      @fingerprint = SchemaFingerprint.compute(self)
      @taxonomy = Taxonomy.new(self)
      freeze
    end

    def ancestors_of(name)
      @ancestors_cache.fetch(name) { raise ArgumentError, "未定義の概念 :#{name}" }
    end

    def children_of(name)
      ancestors_of(name)
      @concepts.keys.select { |key| @concepts.fetch(key).parents.include?(name) }.sort.freeze
    end

    def descendants_of(name)
      ancestors_of(name)
      @descendants.fetch(name, [].freeze)
    end

    attr_reader :taxonomy
    def subsumption(child, parent) = taxonomy.subsumption(child, parent)
    def explain_subsumption(child, parent) = taxonomy.explain_subsumption(child, parent)
    def inferred_parents_of(child) = taxonomy.inferred_parents_of(child)
    def inferred_disjoint_with(name) = taxonomy.inferred_disjoint_with(name)
    def disjointness(a, b) = taxonomy.disjointness(a, b)
    def explain_disjointness(a, b) = taxonomy.explain_disjointness(a, b)
    def equivalent_concepts(name) = taxonomy.equivalent_concepts(name)
    def explain_equivalence(a, b) = taxonomy.explain_equivalence(a, b)
    def redundant_axioms = taxonomy.redundant_axioms
    def inferred_axioms_to_turtle = taxonomy.to_turtle

    def taxonomy_to_mermaid(inferred: false)
      Exporters::Mermaid.taxonomy(self, inferred: inferred)
    end

    def concepts_disjoint?(a, b)
      return taxonomy.disjointness(a, b) == :entailed if taxonomy

      left, right = ancestors_of(a), ancestors_of(b)
      each_disjoint_pair_for(left.size <= right.size ? left : right) do |x, y|
        return true if (left.include?(x) && right.include?(y)) || (left.include?(y) && right.include?(x))
      end
      false
    end

    # 証拠と矛盾の順序を保つため、型の列挙順によらず宣言順で調べる。
    def each_disjoint_pair_for(types)
      if @ordered_pairs.size <= types.size
        @ordered_pairs.each { |pair| yield pair }
        return
      end

      first = nil
      combined = nil
      types.each do |type|
        matches = @pairs_by_type[type]
        next unless matches

        if first
          (combined ||= first.dup).concat(matches)
        else
          first = matches
        end
      end
      return unless first

      indices = combined ? combined.uniq.sort : first
      indices.each { |i| yield @ordered_pairs.fetch(i) }
    end

    def unsatisfiable_concepts = taxonomy.unsatisfiable_concepts

    def explain_unsatisfiable(name) = taxonomy.explain_unsatisfiable(name)

    def new_world
      World.new(self)
    end

    def diff(other)
      SchemaDiff.new(self, other)
    end

    def semantic_diff(other) = SemanticDiff.new(self, other)

    def load_world(path)
      Storage.load_world(self, path)
    end

    def load_timeline(path)
      TimelineStorage.load(self, path)
    end

    def load_fact_diff(path, base: nil)
      Storage.load_fact_diff(self, path, base: base)
    end

    def world_from_turtle(text)
      require_relative "importers/turtle"
      Importers::Turtle.new(self).read(text)
    end

    def to_turtle
      Exporters::Turtle.schema(self)
    end

    private

    def wire_property_hierarchy!
      @super_properties = {}
      @properties.each_value do |spec|
        next unless spec.object?

        # 相互に包含するプロパティは同じ辺を持つ。循環しても各名前は一度だけ処理する。
        seen = Set[spec.name]
        queue = [spec.name]
        queue.each do |name|
          @properties.fetch(name).super_properties.each { |parent| queue << parent if seen.add?(parent) }
        end
        @super_properties[spec.name] = seen.freeze
      end
      @super_properties.freeze
    end

    def wire_inverses!
      @inverses = {}
      @properties.each_value do |spec|
        next unless spec.inverse_of

        other = object_property!(spec.inverse_of)
        register_inverse!(spec.name, other.name)
        register_inverse!(other.name, spec.name)
      end
      @inverses.freeze
    end

    def register_inverse!(name, inverse)
      if @inverses.key?(name) && @inverses[name] != inverse
        raise ArgumentError, ":#{name} に複数の逆プロパティが指定されています"
      end
      @inverses[name] = inverse
    end

    def wire_inheritance!(name, visiting)
      return if @ancestors_cache.key?(name)
      raise ArgumentError, "循環継承: :#{name}" unless visiting.add?(name)

      meta = @concepts.fetch(name) { raise ArgumentError, "未定義の親概念 :#{name}" }
      ancestors = Set[name]
      meta.parents.each do |parent|
        wire_inheritance!(parent, visiting)
        meta.mod.include(@concepts.fetch(parent).mod)
        ancestors.merge(ancestors_of(parent))
      end
      @ancestors_cache[name] = ancestors.freeze
      visiting.delete(name)
    end
  end
end
