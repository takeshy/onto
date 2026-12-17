# frozen_string_literal: true

module Onto
  class Snapshot < Context
    include Query

    attr_reader :individuals

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze)
      types_map.each_value(&:freeze)
      super(schema, records.freeze, types_map.freeze, different_pairs.freeze)
      @individuals = records.transform_values { |rec| ProjectedIndividual.new(rec, self) }.freeze
      freeze
    end

    def [](id)
      @individuals.fetch(id)
    end

    def resolve(value)
      value.is_a?(Symbol) ? @individuals.fetch(value, value) : value
    end

    def explain_not(obj, name)
      id = obj.respond_to?(:id) ? obj.id : obj
      meta = @schema.concepts.fetch(name)
      case membership(id, meta)
      when :asserted  then return ":#{id} は :#{name} と明示されています。"
      when :inherited then return ":#{id} は下位概念を通じて :#{name} に属します。"
      when :inferred  then return ":#{id} は :#{name} と推論されました。"
      end

      reasons = meta.explain_failure(self, id)
      lines = reasons.each_with_index.map { |r, i| "#{i + 1}. #{r}" }
      (["[#{id} が :#{name} と推論されない理由]"] + lines).join("\n")
    end

    def to_mermaid(obj, name)
      id = obj.respond_to?(:id) ? obj.id : obj
      meta = @schema.concepts.fetch(name)
      Exporters::Mermaid.render(self, id, meta, membership(id, meta))
    end

    # 明示した事実と閉鎖だけを出力する。推論結果は書き戻さない。
    def closure_to_turtle
      Exporters::Turtle.individuals(self)
    end

    def to_turtle
      [@schema.to_turtle, closure_to_turtle].join("\n\n")
    end

    private

    def membership(id, meta)
      return unless instance_of?(id, meta.name)
      return :asserted if @records.fetch(id).asserted_types.include?(meta.name)
      return :inferred if meta.satisfied?(self, id)

      :inherited
    end
  end
end
