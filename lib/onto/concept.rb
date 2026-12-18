# frozen_string_literal: true

module Onto
  class ConceptMeta
    include Annotations

    RESERVED_METHODS = %i[id asserted_types inferred_types all_types is_a? kind_of? respond_to?].freeze
    private_constant :RESERVED_METHODS

    attr_reader :name, :mod, :parents, :axioms, :restrictions, :requirements,
                :properties, :conditions, :annotations, :keys

    def initialize(name)
      @name = name
      @mod = Module.new
      @annotations = []
      @parents, @axioms, @properties = [], [], []
      @restrictions = []
      @keys = []
      @readers = {}
    end

    def register_reader(name)
      @properties << name
      reader = @mod.instance_method(name)
      @readers[name] = reader if reader.owner.equal?(@mod)
    end

    def property_reader?(name)
      @readers.key?(name) && @readers[name] == @mod.instance_method(name)
    end

    def finalize!(schema)
      RESERVED_METHODS.each do |method|
        next unless @mod.method_defined?(method) || @mod.private_method_defined?(method)

        raise ArgumentError, "概念 :#{@name} の :#{method} は個体の識別・型照会に使う予約名です"
      end
      # キーは所属が判明した個体同士に適用する。参照先の宣言は前方参照可。
      @keys = @keys.map do |key|
        key.uniq.sort_by do |prop|
          spec = schema.property!(prop)
          [spec.object? || spec.vocabulary ? 0 : 1, prop]
        end.freeze
      end.uniq.sort.freeze
      # 所属から適用する制約と、所属を導出する同値定義を分ける。
      @requirements = (@axioms + @restrictions).freeze
      @refutable = @requirements.select { |rule| rule.respond_to?(:refutation) }.freeze
      @requirements.each do |ax|
        ax.validate!(schema) if ax.respond_to?(:validate!)
        ax.freeze
      end
      @conditions = (@parents.map { |p| Axioms::Parent.new(p) } + @axioms).freeze
      @parents.freeze
      @axioms.freeze
      @restrictions.freeze
      @properties.freeze
      @readers.freeze
      @annotations.freeze
      # Ruby 3.2 はスキーマを定数に代入した時点で入れ子のモジュールに名前を書き込むため、
      # 凍結済みだと FrozenError になる。3.3 以降は名前付けで変更されない。
      @mod.freeze unless RUBY_VERSION < "3.3"
      freeze
    end

    def satisfied?(ctx, id)
      !@axioms.empty? && @conditions.all? { |c| c.satisfied?(ctx, id) }
    end

    def refutable? = !@refutable.empty?

    # C ≡ P ∧ E から ¬E を導くには、¬C と残りの条件すべての証拠が必要。
    def denied_condition_facts(ctx, id, rule)
      return unless @axioms.include?(rule) && ctx.disjoint_from?(id, @name)

      others = @conditions.reject { |condition| condition.equal?(rule) }
      return unless others.all? { |condition| condition.satisfied?(ctx, id) }

      facts = [ctx.exclusion_evidence(id, @name)]
      others.each do |condition|
        facts << if condition.respond_to?(:evidence)
                   condition.evidence(ctx, id)
                 else
                   Evidence.new(:axiom, id, :satisfies, condition.class.name)
                 end
      end
      facts
    end

    # 必要条件の反例は一つで十分。親の非所属は Context が祖先から引き継ぐ。
    def refutation(ctx, id)
      @refutable.each do |rule|
        proof = rule.refutation(ctx, id)
        return Evidence.new(:requirement_excluded, id, :not_a, @name, [proof]) if proof
      end
      nil
    end

    def explain_failure(ctx, id)
      reasons = @conditions.flat_map { |c| c.explain_failure(ctx, id) }
      reasons << ":#{@name} には equivalent_to による定義がありません。" if @axioms.empty?
      reasons
    end

    def to_turtle
      lines = [":#{@name} a owl:Class ."]
      @keys.each do |key|
        properties = key.map { |prop| ":#{prop}" }.join(" ")
        lines << ":#{@name} owl:hasKey ( #{properties} ) ."
      end
      @parents.each { |p| lines << ":#{@name} rdfs:subClassOf :#{p} ." }
      @restrictions.each { |ax| lines << ":#{@name} rdfs:subClassOf #{ax.to_turtle_expr} ." }
      unless @axioms.empty?
        parts = @conditions.map(&:to_turtle_expr)
        expr = parts.one? ? parts.first : "[ a owl:Class ; owl:intersectionOf ( #{parts.join(' ')} ) ]"
        lines << ":#{@name} owl:equivalentClass #{expr} ."
      end
      lines
    end
  end
end
