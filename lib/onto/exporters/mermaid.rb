# frozen_string_literal: true

module Onto
  module Exporters
    module Mermaid
      module_function

      def escape(text)
        text.gsub("#", "#35;").gsub('"', "#quot;").gsub("|", "#124;")
            .gsub("<", "#60;").gsub(">", "#62;").gsub("\n", "<br/>")
      end

      def taxonomy(schema)
        lines = ["graph TD"]
        schema.concepts.each_value do |meta|
          lines << %Q(  c_#{meta.name}["#{meta.name}"])
          meta.parents.each { |parent| lines << "  c_#{parent} --> c_#{meta.name}" }
        end
        lines.uniq.join("\n")
      end

      def render(snapshot, id, meta, kind)
        name = meta.name
        lines = ["graph LR", %Q(  i_#{id}["#{id}"]), %Q(  c_#{name}(["#{name}"]))]
        if kind.nil? && (exclusion = snapshot.exclusion_proof(id, name))
          lines << %Q(  i_#{id} -.->|"#{escape(exclusion.label)}"| c_#{name})
        elsif %i[union_member union_ancestor double_negation limit_member].include?(kind)
          proof = snapshot.evidence(id, name)
          [proof, *proof.premises].each do |fact|
            lines << %Q(  i_#{id} -.->|"#{escape(fact.label)}"| c_#{name})
          end
        elsif kind.nil? || kind == :inferred
          meta.conditions.each { |c| lines.concat(c.to_mermaid_lines(snapshot, id, name)) }
          lines << %Q(  i_#{id} -.->|"equivalent_to の定義なし"| c_#{name}) if meta.axioms.empty?
        end
        # 成功の矢印は個別の条件から出さず、概念全体で一度だけ出す。
        lines << %Q(  i_#{id} ==>|"#{kind}"| c_#{name}) if kind
        lines.uniq.join("\n")
      end
    end
  end
end
