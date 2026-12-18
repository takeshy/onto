# frozen_string_literal: true

module Onto
  # 各前提はその時点ですでに成立した証拠を参照する。
  Evidence = Data.define(:kind, :subject, :predicate, :object, :premises) do
    def self.cardinality(kind, id, prop, count, qualifier, premises)
      object = qualifier ? { count: count, is_a: Axioms::Filler.key(qualifier) }.freeze : count
      new(kind, id, prop, object, premises)
    end

    def initialize(kind:, subject:, predicate:, object:, premises: [])
      super(kind: kind, subject: subject, predicate: predicate, object: object, premises: premises.freeze)
    end

    def sources
      ids = []
      walk { |node, _, _, _, repeated| ids << node.subject if !repeated && node.kind == :source }
      ids.uniq.sort.freeze
    end

    def to_h
      nodes = []
      walk do |node, _, index, parent, repeated|
        unless repeated
          nodes << { kind: node.kind, subject: node.subject, predicate: node.predicate,
                     object: node.object, premises: [] }
        end
        nodes[parent][:premises] << nodes[index] if parent
      end
      nodes.first
    end

    def to_text
      lines = []
      walk do |node, depth, _, _, repeated|
        lines << "#{'  ' * depth}#{node.label}#{'（前掲）' if repeated}"
      end
      lines.join("\n")
    end

    def to_mermaid
      ["graph TD", *mermaid_lines].join("\n")
    end

    def mermaid_lines
      lines = []
      walk do |node, _, index, parent, repeated|
        unless repeated
          text = Exporters::Mermaid.escape(node.label)
          lines << %Q(  e#{index}["#{text}"])
        end
        lines << "  e#{parent} --> e#{index}" if parent
      end
      lines
    end

    def label
      case kind
      when :source then "出典  #{object.fetch(:name)}（:#{subject}）"
      when :asserted then ":#{subject} は :#{object} と明示されています。"
      when :negative_type then ":#{subject} は :#{object} に属さないと明示されています。"
      when :denied_value then ":#{subject} の :#{predicate} に #{object.inspect} は含まれません。"
      when :inferred then ":#{subject} は :#{object} と推論されました。"
      when :subsumption then ":#{subject} は :#{premises.first.object} から包含関係により :#{object} に属します。"
      when :schema_disjoint then ":#{subject} は :#{premises.first.object} と :#{object} の排他性から :#{object} に属しません。"
      when :empty_class then ":#{object} は空なので :#{subject} は所属できません。"
      when :empty_expression then "#{Axioms::Filler.describe(object)}を満たす個体は存在できません。"
      when :inherited then ":#{subject} は下位概念を通じて :#{object} に属します。"
      when :domain, :range then ":#{subject} は :#{predicate} の #{kind} により :#{object} に属します。"
      when :property_range then ":#{subject} の値域（range）は :#{object} です。"
      when :empty_property
        ":#{subject} は排他的な :#{object.first} と :#{object.last} の両方に含まれるため、値を持てません。"
      when :range_refutation then "反例: :#{object} は :#{predicate} の値域と排他的です。"
      when :unproven then ":#{subject} の :#{object} への所属・非所属は、Onto の推論規則ではどちらも証明できませんでした。"
      when :refuted then ":#{subject} は :#{object} に属しません。"
      when :requirement_excluded
        reason = premises.first.kind == :impossible_all ? "全称制約との矛盾" : "必要条件への反例"
        ":#{subject} で :#{object} の#{reason}が見つかりました。"
      when :reason, :conflict then object
      when :requirement
        source = predicate == :nested ? "参照元の制約" : ":#{premises.first.object} の定義（#{predicate}）"
        "#{source}を :#{subject} に適用します。#{requirement_label}"
      when :method then ":#{subject} の #{predicate} は :#{object} が提供します。"
      when :method_conflict
        ":#{predicate} の競合。Ruby の探索順は #{object.map(&:inspect).join(' → ')} です。"
      when :closed then ":#{subject} の :#{predicate} は閉鎖済みです。"
      when :value then ":#{subject} の :#{predicate} に #{object.inspect} が含まれます。"
      when :reflexive then ":#{predicate} は反射的なので :#{subject} は自身を指します。"
      when :negative_assertion, :irreflexive, :asymmetric, :disjoint_property, :negative_inverse,
           :negative_symmetric, :negative_sub_property, :negative_alias
        reason = { negative_assertion: "明示した否定", irreflexive: "非反射性", asymmetric: "非対称性",
                   disjoint_property: "プロパティの排他性", negative_inverse: "逆関係",
                   negative_symmetric: "対称性", negative_sub_property: "上位プロパティの否定",
                   negative_alias: "同一性" }.fetch(kind)
        "#{reason}により :#{subject} の :#{predicate} に #{object.inspect} は含まれません。"
      when :excluded_candidates then ":#{subject} の :#{predicate} では :#{object} とその下位語がすべて否定されています。"
      when :property_difference then ":#{predicate} の肯定と否定から :#{subject} と :#{object} は別個体です。"
      when :required_value then "has_value により :#{subject} の :#{predicate} に #{object.inspect} が含まれます。"
      when :required_reference then ":#{subject} の :#{predicate} の必要数と上位の制約から :#{object} への参照が必要です。"
      when :property_partition then "上位の上限に達し、:#{object} を含める候補が :#{predicate} だけに絞られます。"
      when :partition_exclusion then ":#{object} の上限を満たすどの下位プロパティにも含められないため、:#{subject} は :#{object} に属しません。"
      when :reference_limit then "反例: :#{subject} の :#{predicate} は上限に達しており、:#{object} は追加できません。"
      when :range_value then "範囲条件から :#{subject} の :#{predicate} に #{object.inspect} が必要です。"
      when :data_count then ":#{subject} は#{Axioms::Filler.describe(object)}を満たします。"
      when :data_excess then "反例: :#{predicate} の異なる値が上限 #{object} 個を超えます。"
      when :data_shortage then "反例: :#{predicate} は下限 #{object} 個に達しません。"
      when :boolean_limit then ":#{predicate} の真偽値は最大 2 個です。"
      when :data_limit then "反例: :#{predicate} の上限により #{object.inspect} は追加できません。"
      when :data_some_values_from
        ":#{subject} の :#{predicate} に「#{Axioms::DataRange.describe(object)}」の値が存在します。"
      when :data_all_values_from
        ":#{subject} の :#{predicate} の全値が「#{Axioms::DataRange.describe(object)}」を満たします。"
      when :has_value then ":#{subject} は :#{predicate} に #{object.inspect} を持つ条件を満たします。"
      when :forbidden_value
        "反例: :#{premises.first.object} の全称制約により :#{predicate} に #{object.inspect} を含められません。"
      when :forbidden_reference
        "反例: :#{subject} の全称制約により :#{predicate} に :#{object} を含められません。"
      when :impossible_value
        bound = premises.first
        if bound.kind != :closed
          "反例: #{bound.label}"
        elsif premises.any? { |fact| fact.kind == :value }
          "反例: 閉鎖された :#{bound.predicate} のすべての値が :#{object} と別個体です。"
        else
          "反例: :#{bound.predicate} は空の値集合で閉鎖されています。"
        end
      when :empty_range
        "反例: :#{predicate} の全称制約と「#{Axioms::DataRange.describe(object)}」を同時に満たす値がありません。"
      when :outside_range
        "反例: :#{predicate} の #{premises.first.object.inspect} は「#{Axioms::DataRange.describe(object)}」の範囲外です。"
      when :incompatible_range
        source = premises.first
        "反例: :#{predicate} の「#{Axioms::DataRange.describe(object)}」は " \
          ":#{source.premises.first.object} が必要とする「#{Axioms::DataRange.describe(source.object)}」と両立しません。"
      when :has_term then ":#{subject} の :#{predicate} に :#{object} またはその下位語が含まれます。"
      when :broader then ":#{subject} の上位語は :#{object} です。"
      when :inverse then "逆関係により :#{subject} の :#{predicate} に :#{object} が含まれます。"
      when :transitive then "推移関係により :#{subject} の :#{predicate} に :#{object} が含まれます。"
      when :symmetric then "対称性により :#{subject} の :#{predicate} に :#{object} が含まれます。"
      when :sub_property
        "下位プロパティ :#{premises.first.predicate} により :#{subject} の :#{predicate} に :#{object} が含まれます。"
      when :property_chain
        path = premises.map { |edge| ":#{edge.predicate}" }.join(" → ")
        "プロパティ連鎖（#{path}）により :#{subject} の :#{predicate} に :#{object} が含まれます。"
      when :disjoint then ":#{subject} と :#{object} は排他的です。"
      when :incompatible_classes then "#{Axioms::Filler.operand(subject)} と #{Axioms::Filler.operand(object)} は排他的です。"
      when :union_of then ":#{subject} は #{Axioms::Filler.describe([:union_of, object])} に属します。"
      when :case_split then "条件とその補集合で場合分けすると、どちらでも #{Axioms::Filler.describe(object)} が成立します。"
      when :universal_union then "全称制約により :#{subject} は #{Axioms::Filler.describe([:union_of, object])} に属します。"
      when :required_union then "存在条件を満たせる個体は :#{subject} だけなので #{Axioms::Filler.describe([:union_of, object])} に属します。"
      when :required_exclusion then "存在条件を満たせる個体は :#{subject} だけなので :#{object} に属しません。"
      when :not_union then ":#{subject} は #{object.map { |part| Axioms::Filler.operand(part) }.join('、')} のどれにも属しません。"
      when :union_member then "和集合の候補が一つに絞られたため :#{subject} は :#{object} に属します。"
      when :union_ancestor then "和集合の残る候補に共通するため :#{subject} は :#{object} に属します。"
      when :union_excluded then "反例: 和集合の全候補が除外されたため :#{subject} は :#{object} に属しません。"
      when :union_disjoint then "和集合の残る候補すべてと排他的なため :#{subject} は :#{object} に属しません。"
      when :union_branch_excluded then "和集合への非所属から :#{subject} は :#{object} に属しません。"
      when :intersection_of then ":#{subject} は #{Axioms::Filler.describe([:intersection_of, object])} に属します。"
      when :not_intersection then "反例: :#{subject} は積集合 #{Axioms::Filler.describe([:intersection_of, object])} に属しません。"
      when :intersection_member then "積集合の条件により :#{subject} は :#{object} に属します。"
      when :intersection_excluded then "積集合の条件を満たせないため :#{subject} は :#{object} に属しません。"
      when :intersection_branch_excluded then "積集合の他の条件がすべて成立するため :#{subject} は :#{object} に属しません。"
      when :expression_required, :universal_expression, :required_expression, :count_expression, :limit_expression, :same_expression
        source = { expression_required: "クラス式", universal_expression: "全称制約", required_expression: "存在条件",
                   count_expression: "必要な個数", limit_expression: "個数の上限", same_expression: "同一性" }.fetch(kind)
        "#{source}により :#{subject} は #{Axioms::Filler.describe(object)} に属します。"
      when :complement_of then ":#{subject} は #{Axioms::Filler.operand(object)} の補集合に属します。"
      when :complement_excluded then "補集合の条件により :#{subject} は :#{object} に属しません。"
      when :double_negation then "補集合に属さないため :#{subject} は :#{object} に属します。"
      when :excluded then "全称制約により :#{subject} は :#{object} に属しません。"
      when :universal_type then "全称制約により :#{subject} は :#{object} に属します。"
      when :excluded_subclass then "上位概念に属さないため :#{subject} は :#{object} に属しません。"
      when :closure_conflict
        "#{object.map(&:inspect).join('、')} がすべて同一なら :#{subject} の :#{predicate} の閉鎖と矛盾します。"
      when :universal_conflict
        ":#{subject} の :#{predicate} に :#{object} は含められません。"
      when :required_type_conflict
        ":#{subject} の :#{predicate} に含められるのは #{Axioms::Filler.describe(object)} の個体だけです。"
      when :different
        reason = if premises.empty?
                   "明示"
                 elsif premises.first.kind == :closure_conflict
                   "閉鎖との矛盾"
                 elsif %i[universal_conflict required_type_conflict].include?(premises.first.kind)
                   "全称制約との矛盾"
                 else
                   "型の排他性"
                 end
        ":#{subject} と :#{object} は別個体です（#{reason}）。"
      when :some_values_from
        if Axioms::Filler.restriction_key?(object)
          ":#{subject} の :#{predicate} に#{Axioms::Filler.describe(object)}を満たす個体が存在します。"
        elsif object.is_a?(Array) && object.first == :complement_of && object.last.is_a?(Symbol)
          ":#{subject} の :#{predicate} に :#{object.last} に属さない個体が存在します。"
        else
          ":#{subject} の :#{predicate} に #{Axioms::Filler.describe(object)} が存在します。"
        end
      when :nested_some then "参照先 :#{subject} の :#{predicate} に #{Axioms::Filler.describe(object)} が必要です。"
      when :same_some then "同一性により :#{subject} の :#{predicate} に #{Axioms::Filler.describe(object)} が必要です。"
      when :impossible_some
        facts = premises.first.premises
        closed = facts.first if facts.first&.kind == :closed
        if closed && !facts.any? { |fact| fact.predicate == closed.predicate && fact.kind == :value }
          "反例: :#{closed.predicate} は空の値集合で閉鎖されています。"
        elsif closed && (closed.predicate != predicate || Axioms::Filler.restriction_key?(object))
          "反例: 閉鎖された :#{closed.predicate} の全候補で条件が成立しません。"
        elsif closed
          "反例: 閉鎖された :#{closed.predicate} のすべての値が #{Axioms::Filler.describe(object)} と排他的です。"
        else
          "反例: :#{subject} の :#{predicate} に #{Axioms::Filler.describe(object)} は存在できません。"
        end
      when :filled_total, :filled_union, :remaining_maximum, :remaining_minimum, :combined_minimum,
           :property_minimum, :property_maximum, :range_minimum
        CardinalityImplications.describe(kind, object, premises.first.object)
      when :insufficient_capacity
        ":#{subject} の :#{predicate} は最低 #{object} 個必要ですが、#{premises.last.label}"
      when :nested_all, :nested_count then "参照先 :#{subject} に#{Axioms::Filler.describe(object)}が必要です。"
      when :denied_restriction, :same_denial
        ":#{subject} は#{Axioms::Filler.describe(object)}を満たせません。"
      when :impossible_count
        if premises.first.kind == :min_cardinality
          "反例: :#{subject} の :#{predicate} が上限 #{object[2]} 個を超えます。"
        else
          "反例: :#{subject} は#{Axioms::Filler.describe(object)}を満たせません。#{premises.first.label}"
        end
      when :common_value then "全候補の :#{predicate} に :#{subject} が含まれるため、#{Axioms::Filler.describe(object)}を適用できます。"
      when :same_all, :same_count then "同一性により :#{subject} に#{Axioms::Filler.describe(object)}が必要です。"
      when :impossible_all
        if object.first == :all_values_from_not && premises.size == 2
          "反例: :#{premises.first.object} は :#{object.last} に属します。"
        else
          "反例: :#{subject} は#{Axioms::Filler.describe(object)}を満たせません。"
        end
      when :all_values_from_not then ":#{subject} の :#{predicate} の全要素が :#{object} と排他的です。"
      when :all_values_from
        if Axioms::Filler.restriction_key?(object)
          ":#{subject} の :#{predicate} の全要素が#{Axioms::Filler.describe(object)}を満たします。"
        else
          ":#{subject} の :#{predicate} の全要素が #{Axioms::Filler.describe(object)} に属します。"
        end
      when :qualified_value
        fact = premises.last
        if Axioms::Filler::RESTRICTIONS.include?(fact.kind)
          return ":#{subject} の :#{predicate} のうち :#{object} は個数の対象となる条件を満たします。"
        end
        key = case fact.kind
              when :union_of, :intersection_of, :complement_of then [fact.kind, fact.object]
              else fact.object
              end
        ":#{subject} の :#{predicate} のうち :#{object} は #{Axioms::Filler.describe(key)} に属します。"
      when :count_union then "必要数と候補数が一致するため :#{subject} は #{Axioms::Filler.describe([:union_of, object])} に属します。"
      when :count_exclusion then "必要数と候補数が一致するため :#{subject} は :#{object} に属しません。"
      when :limit_exclusion then "個数の上限に達したため :#{subject} は :#{object} に属しません。"
      when :limit_member then "補集合の個数が上限に達したため :#{subject} は :#{object} に属します。"
      when :required_member then "必要数と候補数が一致するため :#{subject} は :#{object} に属します。"
      when :common_type then "同一個体の候補すべてが :#{object} に属するため :#{subject} も :#{object} に属します。"
      when :count_difference then "必要数と候補数が一致するため :#{subject} と :#{object} は別個体です。"
      when :count_step then ":#{object} の :#{predicate} のうち :#{subject} にない値は高々 1 個です。"
      when :exact_witness then "候補ごとの上限と増分から、:#{subject} の :#{predicate} に#{Axioms::Filler.describe(object)}を満たす値があります。"
      when :min_cardinality
        return "#{counted_values}が少なくとも #{number} 個あります。" if object.is_a?(Hash)

        "#{counted_values}には異なる値が #{number} 個以上あります。"
      when :max_cardinality then "#{counted_values}は #{number} 個以下です。"
      when :exact_cardinality then "#{counted_values}はちょうど #{number} 個です。"
      when :union_upper_bound then "各候補の上限の合計から、#{counted_values}は最大 #{number} 個です。"
      when :disjoint_minimum then "互いに排他的な条件の下限を合計すると、#{counted_values}は最低 #{number} 個必要です。"
      when :outside_minimum then "下位の必要数と下位に含まれない既知の値から、#{counted_values}は最低 #{number} 個必要です。"
      when :upper_bound
        source = case premises.first.kind
                 when :closed then "閉鎖"
                 when :empty_property then "上位プロパティの排他性"
                 when :property_range then ":#{premises.first.subject} の値域 :#{premises.first.object} との排他性"
                 when :incompatible_classes then "積集合の条件の排他性"
                 when :empty_expression then "参照先の条件が成立しないこと"
                 when :reason then ":#{premises.first.subject} が空であること"
                 when :nested_all, :same_all, :nested_count, :same_count, :filled_total, :filled_union, :remaining_maximum,
                      :property_maximum
                   Axioms::Filler.describe(premises.first.object)
                 else ":#{premises.first.object} の制約"
                 end
        "#{source}により #{counted_values}は最大 #{number} 個です。"
      when :functional then ":#{predicate} は functional のため、値は最大 1 個です。"
      when :inverse_functional then ":#{predicate} は inverse_functional のため、:#{subject} を指す個体は最大 1 個です。"
      when :inverse_difference
        "別個体が inverse_functional の :#{predicate} で指す :#{subject} と :#{object} は別個体です。"
      when :has_key then ":#{subject} のキー（#{object.map(&:inspect).join('、')}）の各項目に共通の値があります。"
      when :same_as then ":#{subject} と :#{object} は同一個体です。"
      when :asserted_identity then ":#{subject} と :#{object} の同一性が明示されています。"
      when :same_type then "同一性により :#{subject} は :#{object} に属します。"
      when :same_exclusion then "同一性により :#{subject} は :#{object} に属しません。"
      when :same_union then "同一性により :#{subject} は #{Axioms::Filler.describe([:union_of, object])} に属します。"
      when :same_value then "同一性により :#{subject} の :#{predicate} に #{object.inspect} が含まれます。"
      when :different_alias then "同一性により :#{subject} と :#{object} は別個体です。"
      when :axiom then ":#{subject} は #{object} の条件を満たします。"
      end
    end

    private

    def requirement_label
      case object
      in [:has_value, prop, value, *] then ":#{prop} に #{value.inspect} が必要です。"
      in [:data_some_values_from | :data_all_values_from => quantifier, prop, type, lower, upper]
        scope = quantifier == :data_some_values_from ? "少なくとも一つの値" : "すべての値"
        unit = type == :string ? "の文字数" : ""
        range = [lower && "#{lower} 以上", upper && "#{upper} 以下"].compact.join("かつ")
        ":#{prop} の#{scope}#{unit}が #{range} である必要があります。"
      else Axioms::Filler.describe(object)
      end
    end

    def number
      object.is_a?(Hash) ? object.fetch(:count) : object
    end

    def counted_values
      scope = ":#{subject} の :#{predicate}"
      return "#{scope} " unless object.is_a?(Hash)

      Axioms::Filler.counted_values(scope, object.fetch(:is_a))
    end

    # 同じ導出を複数の条件で共有する場合も一度だけ展開する。
    def walk
      seen = {}.compare_by_identity
      stack = [[self, 0, nil]]
      until stack.empty?
        node, depth, parent = stack.pop
        repeated = seen.key?(node)
        index = seen[node] ||= seen.size
        yield node, depth, index, parent, repeated
        next if repeated

        node.premises.reverse_each { |child| stack << [child, depth + 1, index] }
      end
    end
  end
end
