# frozen_string_literal: true

module Onto
  # 1 回の推論だけで使う。祖先を含む既知の型集合に、確定した型だけを追加する。
  class Reasoner < Context
    def initialize(schema, records, different_pairs = Set.new.freeze)
      types = records.transform_values do |rec|
        rec.asserted_types.each_with_object(Set.new) do |t, set|
          set.merge(schema.ancestors_of(t))
        end
      end
      super(schema, records, types, different_pairs)
    end

    def run
      loop do
        changed = false
        @types_map.each do |id, known|
          @schema.concepts.each do |name, meta|
            next if known.include?(name)
            next unless meta.satisfied?(self, id)

            known.merge(@schema.ancestors_of(name))
            changed = true
          end
        end
        break unless changed
      end

      check_consistency!
      Snapshot.new(@schema, @records, @types_map, @different_pairs)
    end

    private

    def check_consistency!
      errors = []
      @types_map.each do |id, types|
        # 各集合は祖先を含むため、宣言されたペアを一度ずつ調べればよい。
        @schema.disjoint_pairs.each do |a, b|
          if types.include?(a) && types.include?(b)
            errors << ":#{id} に排他な型 :#{a} と :#{b} が共存しています。"
          end
        end
        types.each do |type|
          @schema.concepts.fetch(type).axioms.each do |ax|
            next unless ax.respond_to?(:contradictions)

            ax.contradictions(self, id).each { |msg| errors << ":#{id} (:#{type}) の #{msg}" }
          end
        end
      end
      raise InconsistencyError, errors.join("\n") unless errors.empty?
    end
  end
end
