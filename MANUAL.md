# Onto 使い方マニュアル（はじめての方向け）

このマニュアルは、**オントロジー（Ontology）や OWL の専門知識がない方でも**、Onto を実用的に使い始められるようにまとめたガイドです。

詳しい仕様や全機能のリファレンスは [目的別ガイド](README.md#目的別ガイド) と [API.md](API.md) を参照してください。

---

## 1. はじめに：Onto を使うと何がどう便利になるのか？

### 一言でいうと？

Onto は、**「データの中身を見て、自動的に分類し、その分類に応じた Ruby メソッドを使えるようにするライブラリ」** です。

オントロジーという難しい言葉が出てきますが、最初はこう考えて大丈夫です。

- **ルールブック（設計図）** と **データ（事実）** を分けて書く
- ルールに照らして「この商品はどれに当てはまるか」を **Onto が自動で判定** してくれる

---

### ふつうの Ruby コードと何が違うの？（5つのうれしいこと）

たとえば、カフェのメニュー管理アプリを作るとします。
「材料がすべて乳製品ではない飲み物には、アレルギー安心バッジを表示したい」と考えたとき、ふつうの Ruby では次のように `if` 文を書くことが多いでしょう。

```ruby
# ふつうの Ruby の書き方
def allergy_badge(drink)
  if drink.ingredients.none? { |i| i.category == :dairy }
    "🌿 乳製品不使用"
  end
end
```

シンプルに見えますが、実際の業務では次のような問題が起きがちです。

- まだ材料を1つしか登録していない（入力途中）の飲み物にも、`none?` が `true` になって **誤って「乳製品不使用」と表示してしまう**
- 「材料の原料（オーツミルクの原料はオーツ麦）」のように **何段階もたどる条件** が増えると、`if` 文がどんどん複雑になる
- 別の画面やバッチ処理に似たような `if` 文がコピーされて、**ルール変更のたびに修正漏れが起きる**
- 「なぜこの商品にバッジが付いたのか／付かなかったのか」を **あとから説明できない**
- 手動で「乳製品不使用」タグを付けた商品に、うっかり牛乳を追加しても **矛盾に気づけない**

Onto を使うと、これらをまとめて解決できます。

#### 便利になること ①：`if` 文を書かずに、条件に合うものだけ自動でメソッドが生える

「乳製品不使用」の条件と、`allergy_badge` メソッドをルールブックに書いておくだけで、条件を満たす飲み物にだけ自動で `allergy_badge` が使えるようになります。
材料を牛乳に変えて再判定すると、そのメソッドは自動で外れます。

#### 便利になること ②：「まだわからない（未確定）」を安全に扱える

ふつうのプログラムは「牛乳が見つからない ＝ 乳製品不使用」と早合点しがちです。
Onto は **「これで材料は全部です（確定）」と明示するまで、勝手に「乳製品不使用」とは決めつけません**。アレルギー表示や審査など、見落としが許されない業務で特に強力です。

#### 便利になること ③：「なぜそうなったか／なぜダメだったか」を理由付きで説明してくれる

`explain` や `explain_not` を呼ぶだけで、「材料リストがまだ確定していないから」「牛乳が乳製品だから」といった **判定の根拠を文章や図（Mermaid）で出力** できます。問い合わせ対応やデバッグが劇的に楽になります。

たとえば [最小の動くサンプル](#最小の動くサンプル) で、材料を閉鎖したラテについて `explain` を呼ぶと、次の文章が返ります。

```ruby
puts snapshot.explain(:latte, :DairyFree)
```

```text
:latte は :DairyFree と推論されました。
  :latte は :Drink と明示されています。
  :latte の :ingredients の全要素が :Dairy と排他的です。
    :latte の :ingredients は閉鎖済みです。
    :latte の :ingredients に :oats が含まれます。
      :Plant と :Dairy は排他的です。
        :oats は :Plant と明示されています。
```

材料を牛乳に変えると、`explain_not` は当てはまらない理由と反例を返します。

```ruby
puts snapshot.explain_not(:latte, :DairyFree)
```

```text
:latte は :DairyFree に属しません。
  :latte で :DairyFree の全称制約との矛盾が見つかりました。
    反例: :milk は :Dairy に属します。
      :latte の :ingredients に :milk が含まれます。
      :milk は :Dairy と明示されています。
```

同じ根拠は `to_mermaid` で図にもできます。`puts snapshot.to_mermaid(:latte, :DairyFree)` が出力する Mermaid をそのまま描画すると、次のようになります。

**DairyFree と推論された場合**（太い矢印が推論結果）

```mermaid
graph LR
  i_latte["latte"]
  c_DairyFree(["DairyFree"])
  i_latte -->|"親の型"| c_Drink["Drink"]
  i_latte -->|":ingredients"| i_oats["oats"]
  i_latte ==>|"inferred"| c_DairyFree
```

**DairyFree に属さない場合**（点線が非所属、その先が根拠の連鎖）

```mermaid
graph LR
  i_latte["latte"]
  c_DairyFree(["DairyFree"])
  i_latte -->|":ingredients"| i_milk["milk"]
  i_latte -.->|"非所属"| c_DairyFree
  c_DairyFree -.->|"根拠"| e0
  e0[":latte で :DairyFree の全称制約との矛盾が見つかりました。"]
  e1["反例: :milk は :Dairy に属します。"]
  e0 --> e1
  e2[":latte の :ingredients に :milk が含まれます。"]
  e1 --> e2
  e3[":milk は :Dairy と明示されています。"]
  e1 --> e3
```

出力された Mermaid は、GitHub の Markdown や [Mermaid Live Editor](https://mermaid.live/) に貼るとそのまま図になります。

#### 便利になること ④：データの矛盾を自動で見つけ、直し方の候補まで出してくれる

「乳製品不使用」と明示した飲み物に「牛乳」を入れると、判定時に **矛盾（エラー）として即座に検出** します。さらに `repairs` を使えば、「どの入力を取り消せば矛盾が解消するか」の候補まで提案してくれます。

#### 便利になること ⑤：本番データを壊さずに「もし変えたら？」を試せる

`what_if` を使うと、元のデータを一切書き換えずに「牛乳に変えたらどのメソッドが消えるか」「クーポンを足したら割引がどう変わるか」を事前にシミュレーションできます。判定結果（スナップショット）は書き換わらないため、変更前と変更後を `diff` で安全に比べられます。

---

### 向いている用途・向かない用途と、既存アプリへの組み込み方

Onto は万能のデータベース代わりではなく、**ルール判定・分類・検証に特化したエンジン** です。

- **向いている用途**：アレルギー・割引・審査・公開条件など、条件が何段階にも絡み合い「なぜそう判定されたか」「未確定かどうか」を安全に扱いたい領域。
- **向かない用途**：単純な CRUD や 1〜2 個のシンプルな `if` で済む処理、あるいは数十万件のレコードを丸ごとメモリに載せて一括処理するような用途。

**Rails / ActiveRecord など既存アプリとの併用イメージ**としては、DB のモデルをすべて `world.individual` に置き換える必要はありません。
「注文1件とそれに紐づく商品・会員」「公開チェック対象のメニュー数十件」のように、**判定したい単位の必要な属性だけを DB から `world` に渡して、分類・説明・入力検証の結果を受け取る** のが自然で扱いやすい使い方です。

---

### 専門用語のざっくり言い換え表

ドキュメントにはオントロジー由来の用語が出てきますが、次のイメージで読めばOKです。

| Onto の用語 | ざっくりした意味 | カフェの例 |
| --- | --- | --- |
| **スキーマ** (`Onto.define`) | ルールブック・設計図 | カフェ全体のルール定義 |
| **概念** (`concept`) | 分類・タグ・役割（Ruby の Module になる） | `Drink`、`Dairy`、`DairyFree` |
| **個体** (`individual`) | 具体的なデータ1件 | `:oat_latte`、`:milk`、`:oats` |
| **プロパティ** (`property`) | データが持つ項目・関連 | `ingredients`（材料）、`price`（価格） |
| **ワールド** (`world`) | データを編集する「作業台」 | 登録・変更中のデータ一式 |
| **推論** (`world.reason`) | ルールブックに照らして自動判定すること | 全商品の分類を計算する |
| **スナップショット** (`snapshot`) | 判定が終わった瞬間の「確定結果」（不変） | 判定済みのメニュー一覧 |
| **排他** (`disjoint_with`) | 「絶対に両立しない」という宣言 | 植物性(`Plant`)と乳製品(`Dairy`)は両立しない |
| **閉鎖** (`close_property!`) | 「このリストはこれで全部」と確定すること | ラテの材料をすべて入力し終えた宣言 |

---

## 2. 5分でわかる基本の流れ

Onto を使う流れは、いつも次の **4ステップ** です。

```mermaid
flowchart LR
  s1["1. ルールを書く<br/>Onto.define"] --> s2["2. データを入れる<br/>schema.new_world<br/>world.individual"]
  s2 --> s3["3. 判定する<br/>world.reason"]
  s3 --> s4["4. 結果を使う<br/>メソッド呼び出し<br/>検索・理由確認"]
```

### インストール

Ruby 3.3 以上が必要です。アプリケーションの `Gemfile` に追加して `bundle install` します。

```ruby
gem "onto", git: "https://github.com/takeshy/onto.git", branch: "main"
```

このリポジトリの手元で試す場合は、リポジトリのルートで次のように `ruby -Ilib` を付けて実行できます。

```sh
ruby -Ilib examples/cafe.rb
```

### 最小の動くサンプル

次のコードを動かしながら、4ステップを見てみましょう。

```ruby
require "onto"

# 1. ルールブック（スキーマ）を書く
Cafe = Onto.define(prefix: "https://example.org/cafe#") do
  concept :Drink do
    property :ingredients, multiple: true
  end

  concept :Plant do
    disjoint_with :Dairy   # Plant と Dairy は絶対に両立しない
  end

  concept :Dairy

  concept :DairyFree do
    sub_class_of :Drink    # DairyFree は Drink の一種
    # 材料がすべて「Dairy ではない」なら DairyFree とみなす
    equivalent_to all_values_from(:ingredients, not_a: :Dairy)

    # DairyFree と判定された飲み物だけ使えるメソッド
    def allergy_badge
      "🌿 乳製品不使用"
    end
  end
end

# 2. 作業台（ワールド）にデータを入れる
world = Cafe.new_world
world.individual(:oats, type: :Plant)
world.individual(:milk, type: :Dairy)

latte = world.individual(:latte, type: :Drink)
latte.ingredients = [:oats]

# 3. 判定する（まだ材料リストを確定していない状態）
draft = world.reason
puts draft[:latte].respond_to?(:allergy_badge)  # => false
puts draft.explain_not(:latte, :DairyFree)
# => :latte の :DairyFree への所属・非所属は、Onto の推論規則ではどちらも証明できませんでした。
#    1. :ingredients が未閉鎖です。

# 材料リストが「これで全部」と確定（閉鎖）する
latte.close_property!(:ingredients)

# もう一度判定する
before = world.reason

# 4. 結果を使う
puts before[:latte].is_a?(Cafe::DairyFree)      # => true
puts before[:latte].allergy_badge               # => 🌿 乳製品不使用

# 材料を牛乳に変えて再判定してみる
latte.ingredients = [:milk]
after = world.reason

puts after[:latte].respond_to?(:allergy_badge)  # => false
puts after.explain_not(:latte, :DairyFree)
# => :latte は :DairyFree に属しません。
#      :latte で :DairyFree の全称制約との矛盾が見つかりました。
#        反例: :milk は :Dairy に属します。
#      ...

# 変更前のスナップショット（before）は壊れずそのまま残る！
puts before[:latte].allergy_badge               # => 🌿 乳製品不使用
```

### ここがポイント：`close_property!` はなぜ必要？

上の例で、`latte.ingredients = [:oats]` と書いた直後は `DairyFree` になりませんでした。
理由はシンプルで、**「オーツ麦以外にも、まだ入力していない材料（牛乳など）があるかもしれない」** と Onto が慎重に判断したからです。

- **「1つでも入っていればOK」な条件**（例：コーヒーが入っているか）は、閉鎖しなくても判定できます。
- **「すべて〇〇であること」という条件**（例：材料がすべて乳製品ではない）は、`close_property!(:ingredients)` で「材料はこれで全部です」と確定したときに初めて成立します。
- 一度 `close_property!` したあとで `latte.ingredients = [:oats, :soy]` のように値を入れ替えても、**閉鎖状態は維持** されます。再び未閉鎖に戻したいときは `latte.open_property!(:ingredients)` を呼びます。

---

## 3. よく使うルールの書き方（やりたいこと別レシピ）

`Onto.define` の中で、よく使う条件の書き方を「やりたいこと」別にまとめました。

> **プロパティの単一値／複数値について**：`property :ingredients, multiple: true` のように `multiple: true` を付けると、単一の値を渡しても自動で配列として保持されます。逆に `multiple: false` に配列を渡すとエラーになります（省略時は単一値・配列のどちらもそのまま受け取ります）。

### ① 分類の上下関係を作る（継承）

「コーヒーは飲み物の一種」のように親子関係を作ります。親のプロパティやメソッドは子にも引き継がれます。

```ruby
concept :Drink do
  property :price, type: :integer
end

concept :Coffee do
  sub_class_of :Drink
end
```

### ② 絶対に両立しない関係を書く（排他）

「植物性」と「乳製品」のように、同時に当てはまることがない分類を宣言します。
**「乳製品ではない」と証明するためにとても重要** です。

```ruby
concept :Plant do
  disjoint_with :Dairy
end
concept :Dairy
```

> **コツ**：「〜ではない」を自動判定させたいときは、`disjoint_with` を書いておきます。書かれていないと、Onto は「Plant かつ Dairy のものがあるかもしれない」と考えます。

### ③ 「〜を1つ以上含んでいたら」（存在条件）

材料に `CoffeeBean` が1つでも入っていたら `ContainsCoffee` に分類します。リストの閉鎖は不要です。

```ruby
concept :ContainsCoffee do
  sub_class_of :Drink
  equivalent_to some_values_from(:ingredients, is_a: :CoffeeBean)

  def coffee_badge = "コーヒー入り"
end
```

### ④ 「〜がすべて〇〇だったら」（全称条件）

材料がすべて `Dairy` ではない（またはすべて `Plant` である）場合に分類します。リストの閉鎖（`close_property!`）が必要です。

```ruby
concept :DairyFree do
  sub_class_of :Drink
  equivalent_to all_values_from(:ingredients, not_a: :Dairy)
end

concept :AllPlant do
  sub_class_of :Drink
  equivalent_to all_values_from(:ingredients, is_a: :Plant)
end
```

> **落とし穴（空リスト＋閉鎖）**：材料を空配列 `[]` にしたまま `close_property!(:ingredients)` を呼ぶと、「乳製品という反例が1つもない」ため `DairyFree` が成立します。実務で「材料が未入力のまま乳製品不使用になる」のを防ぐには、第5章の `Onto.profile` で `required :ingredients` を併用します。

### ⑤ 「〜が N 個以上／以下／ちょうど N 個なら」（個数条件）

たとえば「材料が2種類以上ある飲み物」を `Blend` にします。

```ruby
concept :Blend do
  sub_class_of :Drink
  equivalent_to min_cardinality(:ingredients, 2)

  def blend_badge = "材料2種以上"
end
```

- `min_cardinality(:items, 2)`：2個以上
- `max_cardinality(:items, 3)`：3個以下（上限の判定には閉鎖が必要）
- `exact_cardinality(:items, 2)`：ちょうど2個
- `is_a: :Drink` を付けると「飲み物が2個以上」のように種類を絞って数えられます。
- 数値・文字列などの値プロパティの個数には `data_min_cardinality` / `data_max_cardinality` / `data_exact_cardinality` を使えます。

> **注意**：`min_cardinality` で「2個以上」と判定するには、2つのデータが「別物であること」が分かる必要があります。互いに排他的な型（例：`Plant` と `Dairy`）なら自動で別物と分かりますが、同じ系統のものは `world.assert_different!` で別物だと宣言します。
>
> ```ruby
> world.individual(:oats, type: :Plant)
> world.individual(:soy, type: :Plant)
> latte = world.individual(:latte, type: :Drink)
> latte.ingredients = [:oats, :soy]
>
> world.reason.classify(:latte, :Blend)   # => :unknown（同じ :Plant なので別物か未確定）
> world.assert_different!(:oats, :soy)
> world.reason.classify(:latte, :Blend)   # => :entailed（2種類以上と確定！）
> ```

### ⑥ 「特定の値を持っていたら」（値の一致）

たとえば `coupon` プロパティが `"SPRING"` の注文を分類します。

```ruby
concept :Order do
  property :coupon, type: :string
end

concept :SpringOrder do
  sub_class_of :Order
  equivalent_to has_value(:coupon, "SPRING")

  def discount = 100
end
```

### ⑦ 「価格が〇〇円以上なら」「文字数が〇〇文字なら」（数値・文字列の範囲）

整数や文字列の値の範囲で分類できます。

```ruby
concept :PremiumDrink do
  sub_class_of :Drink
  equivalent_to data_some_values_from(:price, gte: 800)  # 800円以上

  def premium_badge = "プレミアム"
end
```

- 整数：`gt:`（より大きい）、`gte:`（以上）、`lt:`（未満）、`lte:`（以下）
- 文字列：`min_length:`、`max_length:`、`length:`

### ⑧ 条件を AND / OR / NOT で組み合わせる

複数の条件を組み合わせられます（以下は `Order`、`Member`、`DineInOrder`、`TakeoutOrder` などが定義済みの例です）。

```ruby
# AND（両方満たす）：会員の注文 かつ コーヒーを含む
concept :MemberCoffeeOrder do
  equivalent_to intersection_of(
    :Order,
    some_values_from(:buyer, is_a: :Member),
    some_values_from(:items, is_a: :Coffee)
  )
end

# OR（どちらかを満たす）：店内飲食 または 持ち帰り
concept :ServedOrder do
  equivalent_to union_of(:DineInOrder, :TakeoutOrder)
end

# NOT（〜ではない）：乳製品不使用ではない商品を1つでも含む注文
concept :NeedsReview do
  sub_class_of :Order
  equivalent_to some_values_from(:items, is_a: complement_of(:DairyFree))
end
```

### ⑨ データ側で「〜ではない」を直接伝える

「この材料は乳製品ではないことがメーカー確認済み」のように、データ単位で否定を明示できます。`world` 側から ID を指定して呼ぶことも、`world[:id]`（個体側）から直接呼ぶこともできます。

```ruby
world.assert_not_type!(:special_milk, :Dairy)         # 型への非所属を明示
world[:special_milk].assert_not_type!(:Dairy)         # 個体側から呼んでも同じ

world.assert_not!(:order, :items, :peanuts)           # 特定の値を持たないことを明示
```

---

## 4. 判定結果（スナップショット）を便利に使う

`snapshot = world.reason` で得られるスナップショットには、業務アプリでそのまま使える便利なメソッドが揃っています。

### 条件に合うデータを検索する

```ruby
# DairyFree に分類された飲み物を一覧取得（Ruby の select 等と組み合わせられる）
# ※ Drink に property :price, type: :integer が定義されている前提
snapshot.instances_of(:DairyFree).select { |d| d.price <= 850 }.map(&:id)

# ingredients に :oats を含む飲み物を逆引きする
snapshot.subjects(:ingredients, :oats).map(&:id)
```

### 「YES / NO / まだわからない」の3値で判定する

`snapshot.classify(id, :ConceptName)` は次の3つのどれかを返します。

| 返り値 | 意味 | 例 |
| --- | --- | --- |
| `:entailed` | 確実に当てはまる（YES） | 材料を閉鎖済みで、すべて非乳製品 |
| `:refuted` | 確実に当てはまらない（NO） | 牛乳が入っている（未閉鎖でも確定） |
| `:unknown` | Onto の規則でどちらも証明できない（未確定） | オーツ麦だけ登録済みで、まだ未閉鎖 |

バッジを表示するのは `:entailed` のときだけにします。`:unknown` なら確認を保留します。`instance_of?` は未確定でも非所属でも `false` を返すので、両者の区別には `classify` を使います。

**未確定の原因は入力不足とは限りません。** この例では材料一覧の確認が必要です。一方で、事実がそろっていても、条件の組み合わせによっては Onto が結論を導けません。`explain_not` で確認する箇所を探し、必要に応じて [同じ事実で両方の可能性が残るかを調べます](guides/classification.md)。

### 判定の理由を確認する（デバッグ・問い合わせ対応）

```ruby
# なぜ DairyFree になったか？
puts snapshot.explain(:latte, :DairyFree)

# なぜ DairyFree にならなかったか？
puts snapshot.explain_not(:latte, :DairyFree)

# なぜ allergy_badge メソッドが使えるのか？
puts snapshot.explain_method(:latte, :allergy_badge)

# Mermaid 形式の図で根拠を出力する
puts snapshot.to_mermaid(:latte, :DairyFree)
```

### 「もしこう変えたら？」を試す（`what_if`）と差分比較（`diff`）

本番用の `world` や `snapshot` を書き換えずに、変更の影響だけを確認できます。

```ruby
# オーツミルクを牛乳に変えたらどうなるか試す
trial = before.what_if do |copy|
  copy[:latte].ingredients = [:milk]
end

if trial.success?
  puts trial.diff.explain                         # 何が変わったか一覧表示
  # => :latte（変更）
  #      :DairyFree の判定  entailed → refuted
  #      :ingredients  [:oats] → [:milk]
  #      失われた型  DairyFree
  #      失われたメソッド  allergy_badge
  p trial.diff[:latte].removed_types              # => [:DairyFree]
  p trial.diff[:latte].removed_methods            # => [:allergy_badge]
else
  # 矛盾が起きた場合はこちらに入る
  puts trial.explain
end

# 元の before は一切変わっていない
puts before[:latte].allergy_badge                 # => 🌿 乳製品不使用
```

変更案をそのまま採用して続きを編集したいときは、`next_world = trial.after.to_world` で新しい作業台を作れます。

---

## 5. ミスや矛盾を防ぐ仕組み

### 入力漏れチェック（`Onto.profile`）

Onto には、次の **2種類のチェック** があります。使い分けるととても整理しやすくなります。

1. **概念ルール（`Onto.define`）**：論理的な分類や矛盾チェック（例：「乳製品不使用なのに牛乳が入っている」はエラー）
2. **入力プロファイル（`Onto.profile`）**：画面掲載前や保存前の「入力必須・文字数・範囲」チェック（例：「価格が未入力」「持ち帰りなのに受取時刻が空」）

```ruby
MenuCheck = Onto.profile(Cafe) do
  target :Drink do
    required :ingredients    # 未入力・空配列を検出
    registered :ingredients  # 登録されていない ID を参照していたら検出
    closed :ingredients      # 材料リストが未閉鎖なら検出
  end
end

report = MenuCheck.validate(draft)
unless report.valid?
  report.violations.each do |v|
    puts "#{v.id} の #{v.property}: #{v.message}"
  end
end
```

他にも `min_value`、`max_value`、`min_length`、`max_length`、`pattern`（正規表現）、`min_count`、`max_count`、`required_if`（条件付き必須）などが使えます。

### 失敗したら元に戻す安全な更新（`world.transaction`）

アプリで `world` を書き換えるとき、「矛盾や入力違反があったら元の状態のままにしておきたい」という場面では `world.transaction` を使います。推論・入力チェック（`validate:`）・契約チェック（`ensure_contract:`）がすべて通ったときだけ変更が反映されます。

```ruby
result = world.transaction(validate: MenuCheck) do |copy|
  copy[:latte].assert_type!(:DairyFree)
  copy[:latte].ingredients = [:milk]
end

if result.committed?
  # 成功したときだけ world が更新され、result.snapshot に結果が入る
  puts result.snapshot[:latte].allergy_badge
else
  # 失敗したら元の world は一切変わらない（conflicts や violations で理由を確認）
  puts "更新を中止しました（矛盾: #{result.conflicts.size} 件）"
end
```

### データの矛盾を調べて、直し方の候補を見る

「乳製品不使用（`DairyFree`）」と手動で付けたラテに牛乳を入れると、`world.reason` が `Onto::InconsistencyError` を投げます。

```ruby
world[:latte].assert_type!(:DairyFree)
world[:latte].ingredients = [:milk]

begin
  world.reason
rescue Onto::InconsistencyError => e
  # どこが矛盾したか詳しく見る
  e.conflicts.each { |c| puts c.to_text }
end

# 「どこを取り消せば矛盾が直るか」の候補を自動で探す
report = world.repairs
report.candidates.each do |candidate|
  puts candidate.explain
end
# => :milk の :Dairy への所属を撤回
#    :latte の :DairyFree への所属を撤回
#    :latte の :ingredients から :milk を除去
#    :latte の :ingredients の閉鎖を解除

# 選んだ修正案を安全に適用する（途中で別変更が入っていれば適用を止める）
# report.apply_to(world, report.candidates.first)
```

> **補足**：論理矛盾の解消だけでなく、「ある契約（`Onto.contract`）を満たすために何を追加・撤回すればよいか」を探す `world.repairs_for(contract)` もあります。

### ルール自体のバグをテストする

ルールが増えてきたら、次の方法でルールブック自体を検査できます。

1. **絶対に誰も所属できない概念や、冗長なルールがないか調べる**（データを作る前にわかる）
   ```ruby
   Cafe.unsatisfiable_concepts
   # => []（問題がなければ空配列。矛盾した概念があれば [:Impossible] のように返る）

   # 定義から自動で導かれる上下関係・同値・排他や、冗長なルールも確認できる
   # Cafe.redundant_axioms
   ```
2. **業務ルールの自動テストを書く（`Onto.spec`）**
   そのまま Ruby スクリプトとして実行できます。すべて通れば `Onto::Spec::Result`（シナリオ数と検査数）を返し、期待と違えば `Onto::SpecFailure` 例外が発生します（Minitest や RSpec の中でもそのまま呼べます）。
   ```ruby
   result = Onto.spec(Cafe) do
     scenario "材料が未閉鎖なら未確定" do
       individual(:oats, type: :Plant)
       individual(:latte, type: :Drink) { |d| d.ingredients = [:oats] }
       unknown :latte, :DairyFree
     end

     scenario "材料を閉鎖すれば乳製品不使用になりバッジが使える" do
       individual(:oats, type: :Plant)
       individual(:latte, type: :Drink) do |d|
         d.ingredients = [:oats]
         d.close_property!(:ingredients)
       end
       entails :latte, :DairyFree
       responds_to :latte, :allergy_badge
     end
   end

   puts "OK: #{result.scenarios} シナリオ / #{result.assertions} 検査"
   # => OK: 2 シナリオ / 3 検査
   ```

---

## 6. 実務で役立つ応用機能（必要なときに読む）

基本に慣れたら、次のような機能も使えます。詳細は [目的別ガイド](README.md#目的別ガイド) を参照してください。

- **有効期間付きの事実と日時指定の判定（`world.timeline`）**
  「2026年1月〜12月だけ会員」「来月から価格改定」のように期間付きで事実を登録し、`timeline.reason(at: date)` で任意の日時の状態を判定したり、`timeline.intervals` で特定の分類やメソッドが有効な期間を調べたりできます。
- **期待する推論結果の「契約」（`Onto.contract`）**
  「この注文では必ず `points` が使えること」といった期待を契約として定義し、`world.transaction(ensure_contract:)` や `world.repairs_for(contract)`、スキーマ変更前後の移行チェック（`comparison.preview`）に使い回せます。
- **ルールの分割と再利用（`Onto.fragment` / `import`）**
  商品・顧客・注文のようにドメインごとにルールを別ファイルに分け、複数のアプリで共用できます。
- **データの保存・差分・三方向マージ（`save` / `fact_diff` / `base.merge`）**
  `world.save(path)` で JSON に保存できるほか、`fact_diff` で変更分だけを保存・取り消し（`reverse`）したり、`base.merge(local, remote)` で独立した編集を統合して競合を解決したりできます。
- **出典の記録と監査（`world.source` / `retract_source!`）**
  「このデータは原材料メーカーから」「この一覧はレシピ台帳から」のように情報源を記録し、`evidence.sources` や `essential_sources` で判定の根拠となった出典をたどれます。特定の情報源の事実をまとめて撤回する `world.retract_source!` もあります。
- **スキーマの論理解析・比較（`schema.taxonomy` / `semantic_diff`）**
  データを入れる前に、定義から自動で導かれる上下関係・同値関係・排他関係を確認したり、スキーマ改定前後で論理的な判定がどう変わるかを `before.semantic_diff(after)` で比較したりできます。
- **用語集・カテゴリ階層の管理（`vocabulary`）**
  「コーヒー ＞ ラテ」のような分類語彙や、別名検索（`lookup`）、非推奨カテゴリの自動置き換え（`with_term_replacements`）ができます。
- **外部ツールとの連携**
  - Mermaid 形式の図出力（`to_mermaid` / `taxonomy_to_mermaid`）
  - 標準形式の OWL Turtle 出力・読み込み（`to_turtle` / `world_from_turtle`）
  - SHACL 検証ルールの出力（`profile.to_shacl`）
  - SPARQL クエリ（`snapshot.sparql`）

---

## 7. つまずきやすいポイント Q&A

### Q1. 条件を満たしているはずなのに、期待した概念に分類されません

よくある原因は次の3つです。まずは `puts snapshot.explain_not(:対象ID, :概念名)` を実行してみてください。

1. **`close_property!` を呼んでいない**
   `all_values_from` や `max_cardinality` を使うときは、「リストはこれで全部」と閉鎖する必要があります。
2. **「〜ではない」と証明する根拠が足りない**
   `not_a: :Dairy` や `complement_of(:Dairy)` を満たすには、次のいずれかで `:Dairy` ではないと分かる必要があります。
   - 材料の型が `:Dairy` と排他的である（`disjoint_with :Dairy`）
   - データ側で非所属を明示している（`assert_not_type!(:item, :Dairy)`）
   - 逆向きの推論から導かれる（例：`DairyFree` と明示した飲み物の材料は、自動的に「`:Dairy` ではない」と推論される）
3. **2つのデータが別物だと証明できていない**
   `min_cardinality(:ingredients, 2)` などで個数を数えるとき、2つの ID が同じものの別名かもしれない場合は2個と数えません。排他的な型にするか、`world.assert_different!(:a, :b)` を宣言します。

### Q2. 同じ名前のメソッドが2つの概念に定義されていたらどうなりますか？

たとえば「会員割引」と「クーポン割引」の両方に `offer` メソッドがある場合、Onto は既定では概念名順で1つを選びます。
意図しない競合を検出したいときは次のメソッドを使います。

```ruby
# 競合しているメソッドを一覧で確認する
snapshot.method_conflicts(:order)

# 競合があればエラーにして気づけるようにする
world.reason(strict_methods: true)
```

優先順位を決めたいときは、両方を継承する子概念を作ってメソッドを定義すると明示的に制御できます。

### Q3. `world` のデータを書き換えたのに、前の変数の結果が変わりません

`snapshot = world.reason` で作ったスナップショットは **不変（書き換わらない）** です。
データを変更したら、もう一度 `world.reason` を呼んで新しいスナップショットを取得してください。
（前回のスナップショットを渡す `world.reason(previous: before)` を使うと、変わった部分だけ効率よく再計算できます。）

### Q4. `Onto.define` のルールと `Onto.profile` はどう使い分けるのがいいですか？

- **データの意味や自動分類、絶対に起きてはいけない矛盾** → `Onto.define`（概念ルール）
- **フォームの必須入力、文字数制限、公開前のチェックリスト** → `Onto.profile`（入力検証）

たとえば「材料が空の飲み物」は、入力途中なら保存したいけれどメニュー公開前には弾きたい、という場面では `Onto.profile` に `required :ingredients` を書きます。

---

## 次のステップ

リポジトリの `examples/` には、すぐ実行できるサンプルがたくさん入っています。まずはカフェと店舗の例を動かしてみるのがおすすめです。

```sh
ruby -Ilib examples/cafe.rb
ruby -Ilib examples/shop.rb
ruby -Ilib examples/timeline.rb
ruby -Ilib examples/offers.rb
ruby -Ilib examples/conflicts.rb
ruby -Ilib examples/cafe_spec.rb
```

すべての機能と詳細な仕様については、[目的別ガイド](README.md#目的別ガイド) と [API.md](API.md) をご覧ください。
