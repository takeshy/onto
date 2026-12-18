# frozen_string_literal: true

module Onto
  module Axioms
    # 定義式の一項として親への所属を扱う。sub_class_of 単独では逆向きに分類しない。
    class Parent
      attr_reader :name

      def initialize(name)
        @name = name
        freeze
      end

      def satisfied?(ctx, id)
        ctx.instance_of?(id, @name)
      end

      def evidence(ctx, id)
        ctx.evidence(id, @name)
      end

      def explain_failure(ctx, id)
        satisfied?(ctx, id) ? [] : ["親概念 :#{@name} への所属が未確定です。"]
      end

      def to_turtle_expr
        ":#{@name}"
      end

      def to_mermaid_lines(ctx, id, target)
        if satisfied?(ctx, id)
          [%Q(  i_#{id} -->|"親の型"| c_#{@name}["#{@name}"])]
        else
          [%Q(  i_#{id} -.->|"#{explain_failure(ctx, id).first}"| c_#{target})]
        end
      end
    end
  end
end
