# frozen_string_literal: true

module Onto
  # 推論上の矛盾と Ruby のメソッド選択は別々に検査する。
  class MethodConflictError < StandardError
    attr_reader :conflicts

    def initialize(conflicts)
      @conflicts = conflicts
      lines = conflicts.flat_map do |id, methods|
        methods.map do |name, types|
          ":#{id} の :#{name} が #{types.map(&:inspect).join('、')} で競合しています。"
        end
      end
      super(lines.join("\n"))
    end
  end

  # 実際に投影された個体の探索順を使う。メソッドの本体は実行しない。
  class MethodResolution
    PUBLIC_METHOD = Kernel.instance_method(:public_method)
    SINGLETON_CLASS = Kernel.instance_method(:singleton_class)
    private_constant :PUBLIC_METHOD, :SINGLETON_CLASS

    attr_reader :providers, :owners, :conflicts

    def initialize(item, schema)
      @providers, @owners, @conflicts = {}, {}, {}
      modules = item.all_types.to_h { |type| [schema.concepts.fetch(type).mod, type] }
      order = SINGLETON_CLASS.bind_call(item).ancestors.select { |mod| modules.key?(mod) }
      names = order.flat_map(&:public_instance_methods).uniq.sort
      names.each do |name|
        next unless item.respond_to?(name)

        candidates = lookup(PUBLIC_METHOD.bind_call(item, name), name, modules, order, schema)
        next if candidates.empty?

        @providers[name] = candidates
        @owners[name] = candidates.first
        competing = independent(schema, name, @providers[name])
        @conflicts[name] = competing.freeze if competing.size > 1
      end
      @providers.freeze
      @owners.freeze
      @conflicts.freeze
      freeze
    end

    private

    def lookup(implementation, name, modules, order, schema)
      candidates = []
      while implementation
        mod = implementation.owner
        type = modules[mod] || mixin_owner(mod, modules, order, schema)
        break unless type

        candidates << type if candidates.empty? || mod.public_method_defined?(name, false)
        implementation = implementation.super_method
      end
      candidates.uniq.freeze
    end

    # 補助モジュールを取り込んだ概念を探す。子が継承しただけの実装を子に帰属させない。
    def mixin_owner(mod, modules, order, schema)
      order.each do |owner|
        next unless owner.ancestors.include?(mod)

        type = modules.fetch(owner)
        parents = schema.concepts.fetch(type).parents
        return type unless parents.any? { |parent| schema.concepts.fetch(parent).mod.ancestors.include?(mod) }
      end
      nil
    end

    def independent(schema, name, providers)
      return providers if providers.one?

      # 子によるオーバーライドと同じプロパティの自動生成リーダー同士は競合しない。
      remaining = providers.reject do |type|
        providers.any? { |other| other != type && schema.ancestors_of(other).include?(type) }
      end
      return [] if remaining.all? { |type| schema.concepts.fetch(type).property_reader?(name) }

      remaining
    end
  end
end
