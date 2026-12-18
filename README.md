# Onto

Onto は、データをルールに沿って分類し、その分類に応じた Ruby メソッドを使えるようにするライブラリです。たとえば、ラテの材料を確認できたときだけ「乳製品不使用」のバッジを表示できます。

## まずはラテを分類する

Ruby 3.3 以上を使います。`Onto.define` に分類のルールを書き、`world` に材料を登録します。`world.reason` はその時点の判定結果（スナップショット）を返します。

次の例をリポジトリのルートに `latte.rb` として保存し、`ruby -Ilib latte.rb` を実行します。

```ruby
require "onto"

cafe = Onto.define(prefix: "https://example.org/cafe#") do
  concept(:Drink) { property :ingredients, multiple: true }
  concept(:Plant) { disjoint_with :Dairy }
  concept :Dairy

  concept :DairyFree do
    sub_class_of :Drink
    equivalent_to all_values_from(:ingredients, not_a: :Dairy)
    def allergy_badge = "🌿 乳製品不使用"
  end
end

world = cafe.new_world
world.individual(:oats, type: :Plant)
world.individual(:milk, type: :Dairy)
latte = world.individual(:latte, type: :Drink)
latte.ingredients = [:oats]

draft = world.reason
p draft.classify(:latte, :DairyFree)       # :unknown
puts draft.explain_not(:latte, :DairyFree) # :ingredients が未閉鎖です。

# 材料がこれですべてだと確認した時点で一覧を閉じる
latte.close_property!(:ingredients)
before = world.reason
p before.classify(:latte, :DairyFree)      # :entailed
puts before[:latte].allergy_badge          # 🌿 乳製品不使用

latte.ingredients = [:milk]
after = world.reason
p after.classify(:latte, :DairyFree)       # :refuted
p after[:latte].respond_to?(:allergy_badge) # false
puts before[:latte].allergy_badge          # 変更前の結果はそのまま
```

## 判定の読み方

| `classify` の結果 | Onto が証明できたこと | この例での扱い |
| --- | --- | --- |
| `:entailed` | 所属する | バッジを表示する |
| `:refuted` | 所属しない | 牛乳が反例になるため表示しない |
| `:unknown` | 所属・非所属のどちらも証明できていない | 表示を保留し、根拠を確認する |

**`:unknown` だけでは、事実が足りないのか、Onto の推論規則では結論に届かないのかを区別できません。** この例では、オーツ麦のほかに牛乳も入っている可能性が残ります。`explain_not` で未確認の条件を調べられます。複数のルールを組み合わせたときは、論理的に結論が決まっていても `:unknown` になる場合があります。[両者の具体例と照合方法](guides/classification.md) を参照してください。

## アプリケーションに組み込む

Gemfile に次の行を追加し、`bundle install` を実行します。

```ruby
gem "onto", git: "https://github.com/takeshy/onto.git", branch: "main"
```

## 目的別ガイド

カフェのデモはリポジトリのルートで `ruby -Ilib examples/cafe.rb` を実行します（Ruby 3.4 で確認）。

初めてルールを書く方は [使い方マニュアル](MANUAL.md) へ。メソッド名や引数を調べるには [公開 API 一覧](API.md) を使えます。

| やりたいこと | 読むところ |
| --- | --- |
| サンプルを動かす、手元のソースを使う | [デモとインストール](guides/examples.md) |
| 判定の根拠や不整合の原因をたどる | [判定と根拠](guides/classification.md) |
| 分類ルールを組み立てる | [推論規則](guides/reasoning.md) ・ [値の範囲と個数](guides/counts.md) ・ [プロパティと同一性](guides/properties.md) |
| 定義を再利用する、商品に分類語を付ける | [概念と SKOS 語彙](guides/schema.md) |
| 入力を検査する、データを検索する | [検証プロファイル・SHACL・SPARQL](guides/validation.md) |
| 変更の影響を調べる、矛盾を直す | [仮編集・差分・マージ](guides/changes.md) ・ [修正案の探索と契約](guides/repairs.md) |
| 過去の判定を調べる、データを移行する | [有効期間・保存・スキーマ差分](guides/history.md) |
| テストやベンチマークを実行する | [開発とテスト](guides/development.md) |

## ライセンス

[Apache License 2.0](LICENSE)
