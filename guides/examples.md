# デモとインストール方法

## デモを試す

ソースを展開したディレクトリで実行してください。デモは Ruby 3.4 で動作を確認しています。Ruby 3.2.3 ではスキーマを定数に代入する際に `FrozenError` が発生するため、ローカル変数を使う [最小例](#最小例) を試してください。

```sh
ruby -Ilib examples/cafe.rb
ruby -Ilib examples/shop.rb
ruby -Ilib examples/classification.rb
ruby -Ilib examples/classification.rb --turtle
ruby -Ilib examples/semantic_diff.rb
ruby -Ilib examples/timeline.rb
ruby -Ilib examples/combinations.rb
ruby -Ilib examples/cafe.rb --turtle > cafe.ttl
ruby -Ilib examples/cafe.rb --shacl > menu.shacl.ttl
ruby -Ilib examples/cafe.rb --mermaid > cafe.mmd
ruby -Ilib examples/cafe.rb --mermaid ContainsCoffee > coffee.mmd
ruby -Ilib examples/cafe.rb --mermaid Blend > blend.mmd
ruby -Ilib examples/library.rb
ruby -Ilib examples/latte.rb
ruby -Ilib examples/regions.rb
ruby -Ilib examples/origins.rb
ruby -Ilib examples/orders.rb
ruby -Ilib examples/accounts.rb
ruby -Ilib examples/sets.rb
ruby -Ilib examples/prices.rb
ruby -Ilib examples/service.rb
ruby -Ilib examples/tasting.rb
ruby -Ilib examples/flights.rb
ruby -Ilib examples/roasts.rb
ruby -Ilib examples/pantry.rb
ruby -Ilib examples/bundles.rb
ruby -Ilib examples/review.rb
ruby -Ilib examples/conflicts.rb
ruby -Ilib examples/conflicts.rb --mermaid > conflict.mmd
ruby -Ilib examples/picks.rb
ruby -Ilib examples/trays.rb
ruby -Ilib examples/members.rb
ruby -Ilib examples/shifts.rb
ruby -Ilib examples/offers.rb
ruby -Ilib examples/catalog.rb
ruby -Ilib examples/catalog.rb --replace
ruby -Ilib examples/catalog.rb --turtle
ruby -Ilib examples/catalog.rb --shacl
ruby -Ilib examples/catalog.rb --mermaid
ruby -Ilib examples/upgrade.rb
```

[保存と再検索の例](../examples/archive.rb)は開発用の依存 gem が必要です。`bundle install` の後に `bundle exec ruby -Ilib examples/archive.rb` で実行できます。保存には一時ディレクトリを使います。

[カフェの例](../examples/cafe.rb)では、飲み物を先に登録し、あとで登録した原料からオーツミルク、ラテの順に分類します。`--turtle` と `--mermaid` は閉鎖後の状態を使います。`--mermaid` の概念名を省略すると `DairyFree` の図を出力します。`--shacl` はメニュー掲載用の検証規則を出力します。

| 材料の状態 | ラテに追加されるメソッド |
| --- | --- |
| エスプレッソとオーツミルクが別個体だと明示、未閉鎖 | `coffee_badge`、`blend_badge` |
| 原料と材料を閉鎖 | `coffee_badge`、`blend_badge`、`allergy_badge` |
| オーツミルクを牛乳に変更して再推論 | `coffee_badge`、`blend_badge` |

牛乳への変更後も `blend_badge` が使えるのは、エスプレッソが属する `PlantBased` と牛乳の型 `Dairy` が排他的で、二つの材料が別個体だと分かるためです。変更前のスナップショットでは引き続き三つのメソッドを使えます。

## アプリケーションに組み込む

GitHub から使うには、アプリケーションの Gemfile に次の行を追加し、`bundle install` を実行します。

```ruby
gem "onto", git: "https://github.com/takeshy/onto.git", branch: "main"
```

手元で編集したソースを使う場合は、代わりにプロジェクトの場所を指定します。

```ruby
gem "onto", path: "../onto"
```

手元のソースから gem をビルドしてインストールするには、リポジトリのルートで次のコマンドを実行します。

```sh
bundle exec rake install
```

## 最小例

```ruby
require "onto"

cafe = Onto.define(prefix: "https://example.org/cafe#") do
  concept :Drink do
    property :ingredients, multiple: true
  end

  concept :Plant do
    disjoint_with :Dairy
  end

  concept :Dairy

  concept :DairyFree do
    sub_class_of :Drink
    equivalent_to all_values_from(:ingredients, not_a: :Dairy)

    def allergy_badge
      "🌿 乳製品不使用"
    end
  end
end

world = cafe.new_world
world.individual(:oats, type: :Plant)
world.individual(:milk, type: :Dairy)
latte = world.individual(:latte, type: :Drink)
latte.ingredients = [:oats]

puts world.reason.explain_not(:latte, :DairyFree)
# 1. :ingredients が未閉鎖です。

latte.close_property!(:ingredients)
before = world.reason
puts before[:latte].is_a?(cafe::DairyFree)  # true
puts before[:latte].allergy_badge           # 🌿 乳製品不使用

latte.ingredients = [:milk]
after = world.reason
puts after[:latte].respond_to?(:allergy_badge)  # false
puts after.explain_not(:latte, :DairyFree)
# 抜粋  反例: :milk は :Dairy に属します。

puts before[:latte].ingredients.first.id  # oats
puts after[:latte].ingredients.first.id   # milk
```
