# frozen_string_literal: true

module Onto
  # 一回の比較の中で構造が同じ証明に同じ番号を付ける。共有された前提は一度だけ辿る。
  class EvidenceIndex
    def initialize
      @nodes = {}.compare_by_identity
      @signatures = {}
    end

    def key(root)
      pending = [[root, false]]
      until pending.empty?
        node, visited = pending.pop
        next if @nodes.key?(node)

        if visited || node.premises.empty?
          children = node.premises.map { |child| @nodes.fetch(child) }
          signature = [node.kind, node.subject, node.predicate, node.object, children]
          @nodes[node] = @signatures[signature] ||= @signatures.size
        else
          pending << [node, true]
          node.premises.each { |child| pending << [child, false] }
        end
      end
      @nodes.fetch(root)
    end
  end
  private_constant :EvidenceIndex
end
