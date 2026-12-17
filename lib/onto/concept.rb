# frozen_string_literal: true

module Onto
  class ConceptMeta
    RESERVED_METHODS = %i[id asserted_types inferred_types all_types is_a? kind_of? respond_to?].freeze
    private_constant :RESERVED_METHODS

    attr_reader :name, :mod, :parents, :axioms, :properties, :conditions, :annotations

    def initialize(name)
      @name = name
      @mod = Module.new
      @annotations = []
      @parents, @axioms, @properties = [], [], []
    end

    def annotate(kind, text, lang)
      entry = Annotation.new(kind, text, lang)
      return if @annotations.include?(entry)

      @annotations.each do |other|
        next unless entry.lang == other.lang

        if kind == other.kind && kind != :alt_label
          raise ArgumentError, ":#{@name} の #{kind} は言語ごとに一つ指定してください"
        end
        if other.text == entry.text && kind != :definition && other.kind != :definition
          raise ArgumentError, ":#{@name} の優先名と別名が重複しています"
        end
      end
      @annotations << entry
    end

    def label(lang = nil)
      localized(:pref_label, lang).first
    end

    def alt_labels(lang = nil)
      localized(:alt_label, lang)
    end

    def definition(lang = nil)
      localized(:definition, lang).first
    end

    def finalize!(schema)
      RESERVED_METHODS.each do |method|
        next unless @mod.method_defined?(method) || @mod.private_method_defined?(method)

        raise ArgumentError, "概念 :#{@name} の :#{method} は個体の識別・型照会に使う予約名です"
      end
      @axioms.each do |ax|
        ax.validate!(schema) if ax.respond_to?(:validate!)
        ax.freeze
      end
      @conditions = (@parents.map { |p| Axioms::Parent.new(p) } + @axioms).freeze
      @parents.freeze
      @axioms.freeze
      @properties.freeze
      @annotations.freeze
      @mod.freeze
      freeze
    end

    def satisfied?(ctx, id)
      !@axioms.empty? && @conditions.all? { |c| c.satisfied?(ctx, id) }
    end

    def explain_failure(ctx, id)
      reasons = @conditions.flat_map { |c| c.explain_failure(ctx, id) }
      reasons << ":#{@name} には equivalent_to による定義がありません。" if @axioms.empty?
      reasons
    end

    def to_turtle
      lines = [":#{@name} a owl:Class ."]
      @parents.each { |p| lines << ":#{@name} rdfs:subClassOf :#{p} ." }
      unless @axioms.empty?
        parts = @conditions.map(&:to_turtle_expr)
        expr = parts.one? ? parts.first : "[ a owl:Class ; owl:intersectionOf ( #{parts.join(' ')} ) ]"
        lines << ":#{@name} owl:equivalentClass #{expr} ."
      end
      lines
    end

    private

    def localized(kind, lang)
      tag = Annotation.language(lang)
      @annotations.filter_map { |entry| entry.text if entry.kind == kind && entry.lang == tag }.freeze
    end
  end
end
