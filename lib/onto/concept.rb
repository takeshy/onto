# frozen_string_literal: true

module Onto
  class ConceptMeta
    attr_reader :name, :mod, :parents, :axioms, :properties, :conditions

    def initialize(name)
      @name = name
      @mod = Module.new
      @parents, @axioms, @properties = [], [], []
    end

    def finalize!(schema)
      @axioms.each do |ax|
        ax.validate!(schema) if ax.respond_to?(:validate!)
        ax.freeze
      end
      @conditions = (@parents.map { |p| Axioms::Parent.new(p) } + @axioms).freeze
      @parents.freeze
      @axioms.freeze
      @properties.freeze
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
  end
end
