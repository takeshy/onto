# frozen_string_literal: true

module Onto
  # 採用した証明の前提を外して再推論する。同じ前提だけを使う別の導出順は列挙しない。
  class ProofSet
    include Enumerable
    attr_reader :trials

    def initialize(snapshot, id, name, limit: 8, max_trials: 64)
      unless [limit, max_trials].all? { |n| n.is_a?(Integer) && n.positive? }
        raise ArgumentError, "limit と max_trials は正の整数で指定してください"
      end

      @proofs = []
      @trials = 0
      @truncated = false
      status = snapshot.classify(id, name)
      search(snapshot, id, name, status, limit, max_trials) unless status == :unknown
      @proofs.freeze
      freeze
    end

    def each(&block) = @proofs.each(&block)
    def [](index) = @proofs[index]
    def size = @proofs.size
    alias length size
    def empty? = @proofs.empty?
    def truncated? = @truncated
    def complete? = !truncated?

    private

    def search(snapshot, id, name, status, limit, max_trials)
      explicit = Repairs::Edit.explicit(snapshot.records, snapshot.different_pairs, snapshot.asserted_identity_pairs).to_set
      index = EvidenceIndex.new
      found = Set.new
      queue = [Set.new.freeze]
      seen = queue.to_set
      queue.each do |removed|
        if @proofs.size >= limit
          @truncated = true
          break
        end

        probe = removed.empty? ? snapshot : retry_without(snapshot, removed)
        next unless probe.classify(id, name) == status

        proof = probe.evidence(id, name)
        @proofs << proof if found.add?(index.key(proof))
        Repairs::Edit.supports([proof]).each do |edit|
          next unless explicit.include?(edit) && !removed.include?(edit)

          changes = (removed | [edit]).freeze
          next if seen.include?(changes)
          # 最初の Snapshot は試行に数えない。待ち行列も同じ上限で抑える。
          if queue.size > max_trials
            @truncated = true
            break
          end
          seen << changes
          queue << changes
        end
      end
    end

    def retry_without(snapshot, removed)
      @trials += 1
      copy = snapshot.to_world
      removed.each { |edit| edit.withdraw(copy) }
      copy.reason
    end
  end
end
