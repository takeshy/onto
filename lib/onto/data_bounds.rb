# frozen_string_literal: true

module Onto
  # スキーマ検査と個体の推論で同じ上下限を使う。証明には採用した境界の根拠を残す。
  class DataBounds
    # 区間は展開せず、値域内の否定だけを一度ずつ差し引く。
    class Candidates
      attr_reader :capacity, :proofs

      def initialize(type, interval, negatives)
        @domain = if interval&.empty?
                    []
                  elsif type == :boolean
                    [false, true]
                  elsif type == :integer && interval&.lower && interval.upper
                    interval.lower..interval.upper
                  elsif type == :string && interval&.upper == 0
                    [""]
                  end
        excluded = {}
        if @domain
          negatives.each { |edge| excluded[edge.object] = edge if @domain.include?(edge.object) }
          @capacity = @domain.size - excluded.size
        end
        @excluded = excluded.freeze
        @proofs = excluded.values.freeze
        freeze
      end

      def each
        @domain.each { |v| yield v unless @excluded.key?(v) }
      end
    end

    attr_reader :lower, :upper, :lower_proofs, :upper_proofs, :range_proofs, :candidates

    def initialize(spec, id, values, rules, negatives = [])
      @lower = values.size
      @lower_proofs = values.values.compact
      @upper_proofs = []
      limit(1, [Evidence.new(:functional, id, spec.name, 1)]) if spec.functional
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
      @candidates = Candidates.new(spec.type, ranges.map(&:first).reduce(&:intersect), negatives)
      @range_proofs = ranges.map(&:last)
      @range_proofs << Evidence.new(:boolean_limit, id, spec.name, 2) if spec.type == :boolean
      @range_proofs.concat(@candidates.proofs).freeze
      limit(@candidates.capacity, @range_proofs) if @candidates.capacity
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
