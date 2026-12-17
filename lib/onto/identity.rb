# frozen_string_literal: true

module Onto
  # ID は置換しない。異なる集合を結んだ証明だけを保存するので、証明経路は木になる。
  class Identity
    attr_reader :asserted_pairs

    def initialize(asserted_pairs = Set.new.freeze)
      @groups = {}
      @links = {}
      @asserted_pairs = asserted_pairs
      asserted_pairs.sort.each do |a, b|
        connect(a, b, [Evidence.new(:asserted_identity, a, :same_as, b)])
      end
    end

    def empty? = @groups.empty?

    def same?(a, b)
      a == b || (@groups.key?(a) && @groups[a].equal?(@groups[b]))
    end

    def members(id)
      @groups.fetch(id) { [id].freeze }
    end

    def each_neighbor(id, &block)
      @links[id]&.each(&block)
    end

    def each_group(&block)
      @groups.values.uniq(&:object_id).each(&block)
    end

    def connect(a, b, premises)
      return false if same?(a, b)

      small, large = (@groups[a] ||= [a]), (@groups[b] ||= [b])
      small, large = large, small if small.size > large.size
      large.concat(small)
      small.each { |id| @groups[id] = large }
      proof = Evidence.new(:same_as, a, :same_as, b, premises)
      (@links[a] ||= {})[b] = proof
      (@links[b] ||= {})[a] = proof
      true
    end

    def proof(a, b)
      return unless same?(a, b)
      # 三角形などで木に残らなかった宣言も、問い合わせた組の直接の根拠になる。
      if @asserted_pairs.include?([a, b].sort)
        return Evidence.new(:same_as, a, :same_as, b, [Evidence.new(:asserted_identity, a, :same_as, b)])
      end
      return Evidence.new(:same_as, a, :same_as, b) if a == b

      previous = { a => nil }
      queue = [a]
      queue.each do |id|
        break if previous.key?(b)

        each_neighbor(id) do |other, _|
          next if previous.key?(other)

          previous[other] = id
          queue << other
        end
      end
      path = []
      cur = b
      until cur == a
        parent = previous.fetch(cur)
        path << @links.fetch(parent).fetch(cur)
        cur = parent
      end
      return path.first if path.one? && path.first.subject == a

      Evidence.new(:same_as, a, :same_as, b, path.reverse)
    end

    def freeze
      @groups.each_value(&:freeze)
      @groups.freeze
      @links.each_value(&:freeze)
      @links.freeze
      super
    end
  end
end
