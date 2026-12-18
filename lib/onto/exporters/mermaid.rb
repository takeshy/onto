# frozen_string_literal: true

module Onto
  module Exporters
    module Mermaid
      module_function

      def escape(text)
        text.gsub("#", "#35;").gsub('"', "#quot;").gsub("|", "#124;")
            .gsub("<", "#60;").gsub(">", "#62;").gsub("\n", "<br/>")
      end

      def taxonomy(schema, inferred: false)
        taxonomy = schema.taxonomy if inferred
        lines = ["graph TD"]
        schema.concepts.each_value do |meta|
          lines << %Q(  c_#{meta.name}["#{meta.name}"])
          meta.parents.each { |parent| lines << "  c_#{parent} --> c_#{meta.name}" }
          taxonomy&.inferred_parents_of(meta.name)&.each do |parent|
            lines << "  c_#{parent} -. inferred .-> c_#{meta.name}"
          end
          next unless taxonomy
          if taxonomy.explain_unsatisfiable(meta.name)
            lines << "  c_#{meta.name} -. equivalent .- owl_Nothing[\"owl:Nothing\"]"
          else
            taxonomy.equivalent_concepts(meta.name).each do |other|
              lines << "  c_#{meta.name} -. equivalent .- c_#{other}" if meta.name < other
            end
            taxonomy.inferred_disjoint_with(meta.name).each do |other|
              lines << "  c_#{meta.name} -. disjoint .- c_#{other}" if meta.name < other
            end
          end
        end
        lines.uniq.join("\n")
      end

      def render(snapshot, id, meta, kind)
        name = meta.name
        lines = ["graph LR", %Q(  i_#{id}["#{id}"]), %Q(  c_#{name}(["#{name}"]))]
        if kind.nil? && (exclusion = snapshot.exclusion_evidence(id, name))
          reason = exclusion.premises.first
          if reason&.kind == :impossible_all && reason.premises.size == 2
            edge = reason.premises.first
            lines << %Q(  i_#{id} -->|":#{edge.predicate}"| i_#{edge.object}["#{edge.object}"])
          end
          lines << %Q(  i_#{id} -.->|"非所属"| c_#{name})
          lines << %Q(  c_#{name} -.->|"根拠"| e0)
          lines.concat(exclusion.mermaid_lines)
        elsif kind == :subsumption
          lines << %Q(  c_#{name} -.->|"包含の根拠"| e0)
          lines.concat(snapshot.evidence(id, name).mermaid_lines)
        elsif %i[union_member union_ancestor double_negation limit_member intersection_member].include?(kind)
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
