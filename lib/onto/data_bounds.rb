# frozen_string_literal: true

module Onto
  # スキーマ検査と個体の推論で同じ上下限を使う。証明には採用した境界の根拠を残す。
  class DataBounds
    attr_reader :lower, :upper, :lower_proofs, :upper_proofs, :unique_value, :range_proofs

    def initialize(spec, id, values, rules)
      @lower = values.size
      @lower_proofs = values.values.compact
      @upper_proofs = []
      limit(1, [Evidence.new(:functional, id, spec.name, 1)]) if spec.functional
      limit(2, [Evidence.new(:boolean_limit, id, spec.name, 2)]) if spec.type == :boolean
      ranges = []
      rules.each do |rule, proof|
        case rule
        when Axioms::DataCardinality
          require_count(rule.minimum, proof)
          limit(rule.maximum, [proof]) if rule.maximum
        when Axioms::DataValuesFrom
          if rule.some?
            require_count(1, proof)
          else
            ranges << [rule.range.interval, proof]
          end
        end
      end
      unless ranges.empty?
        interval = ranges.map(&:first).reduce(&:intersect)
        @range_proofs = ranges.map(&:last).freeze
        if interval.lower && interval.lower == interval.upper
          @unique_value = interval.lower if spec.type == :integer
          @unique_value = "" if spec.type == :string && interval.lower.zero?
        end
        capacity = if interval.empty?
                     0
                   elsif spec.type == :integer && interval.lower && interval.upper
                     interval.upper - interval.lower + 1
                   elsif spec.type == :string && interval.upper == 0
                     1
                   end
        limit(capacity, @range_proofs) if capacity
      end
      @lower_proofs.freeze
      @upper_proofs.freeze
      freeze
    end

    def self.for_rules(spec, rules)
      same = rules.select { |r| r.respond_to?(:prop) && r.prop == spec.name }
      values = same.grep(Axioms::HasValue).to_h { |rule| [rule.candidates.first, nil] }
      new(spec, nil, values, same.map { |rule| [rule, nil] })
    end

    private

    def require_count(count, proof)
      return unless count > @lower

      @lower, @lower_proofs = count, [proof]
    end

    def limit(count, proofs)
      return if @upper && @upper <= count

      @upper, @upper_proofs = count, proofs
    end
  end
end
