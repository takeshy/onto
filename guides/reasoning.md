# 概念の条件と推論規則

## 推論と編集

個体の識別と型照会に使う `id`、`asserted_types`、`inferred_types`、`all_types`、`is_a?`、`kind_of?`、`respond_to?` を予約しています。概念やその中で読み込む Module にこれらのメソッドがあると、`Onto.define` は `ArgumentError` を送出します。商品番号を返すメソッドには、たとえば `product_id` を使えます。

- `Onto.define` は概念を Ruby の Module として定義し、定義完了時にスキーマを凍結します。概念名は Ruby の定数名にできる Symbol、個体 ID は `:latte` のような Symbol を使います。
- `sub_class_of :Drink` は親の型とメソッドを継承します。`disjoint_with` は対称で、双方の子孫に適用されます。前方参照も可能です。
- `equivalent_to` があるときは、すべての親への所属と、すべての `equivalent_to` の条件を満たす個体をその概念に分類します。`sub_class_of` に渡した制約は所属した個体に適用します。
- `close_property!` は「この個体について、このプロパティの値は列挙したものですべて」と指定します。空のリストを閉じると全称条件は成立します。値の代入後も閉鎖は続きます。`open_property!` で解除できます。
- `all_values_from(:ingredients, not_a: :Dairy)` を材料の列挙から導くには、閉鎖と、各材料が Dairy に属さないという証拠が必要です。未登録の材料や、非所属の証拠がない材料がある場合は分類を保留します。別の型が同じ全称条件を保証していれば、列挙が未閉鎖でもその保証を使えます。
- `some_values_from(:ingredients, is_a: :CoffeeBean)` は、CoffeeBean に属する既知の材料が一つあれば、未閉鎖でも成立します。閉鎖した材料が空か、すべての材料が CoffeeBean と排他的なら反例です。未登録や型が不明な材料は候補として残ります。
- 編集には `world[:latte]` を使います。配列・文字列は代入で差し替えます。`assert_type!` と `retract_type!` は明示した型を追加・撤回します。
- `world.reason` は新しい型が増えなくなるまで推論し、毎回独立した `Snapshot` を返します。`snapshot[:latte]` から他の個体への参照も同じスナップショット内で解決されます。
- 投影では、所属する型のうち、ほかの所属型の親や祖先にあたらない概念を名前順で優先します。たとえば独立した `Alpha` と `Zeta` が同じメソッドを定義すると、両方に属する個体では `Alpha` が先です。親のメソッド探索には Ruby の `include` 順が使われます。複数の親を宣言した場合は、Ruby では後から `include` した親を先に探索します。
- 排他な型が同じ個体に成立した場合や、すでに所属する概念の制約に既知の反例がある場合、`world.reason` は `Onto::InconsistencyError` を送出します。最後に成功したスナップショットは引き続き使えます。

### 同じ商品に複数の条件を課す

`intersection_of`（積集合）で、同じ個体がすべての条件を満たすことを指定できます。[特典の例](../examples/picks.rb) では「コーヒーか紅茶で、かつ無糖」を一つの式にまとめています。

```ruby
concept :Pick do
  equivalent_to intersection_of(union_of(:Coffee, :Tea), complement_of(:Sweet))

  def badge = "無糖のコーヒー・紅茶"
end

concept :PickOrder do
  sub_class_of :Order
  equivalent_to some_values_from(:items, is_a: intersection_of(union_of(:Coffee, :Tea), complement_of(:Sweet)))

  def offer = "対象ドリンクあり"
end
```

`PickOrder` は、一つの商品が両方の条件を満たすときに成立します。コーヒーと無糖の水を別々に注文しても、コーヒーが無糖かどうかは分かりません。存在条件を二つに分けると、それぞれを別の商品が満たしても成立するため、意味が変わります。

```ruby
require_relative "examples/picks"

world = PicksDemo.new_world
world.reason.classify(:order, :PickOrder)  # => :unknown

world[:iced].assert_type!(:Plain)          # Plain は Sweet と排他的
before = world.reason
before[:order].offer                       # => "対象ドリンクあり"
puts before.explain_method(:iced, :badge)

world[:iced].retract_type!(:Plain)
world[:iced].assert_type!(:Sweet)
world[:order].close_property!(:items)
after = world.reason
after.classify(:order, :PickOrder)         # => :refuted
after[:order].respond_to?(:offer)          # => false
before[:order].respond_to?(:offer)         # => true
```

- `intersection_of` と `union_of` には異なる条件を 2 個以上指定します。各条件は概念名の Symbol、積集合、和集合、補集合のいずれかです。`complement_of` にも同じ種類の条件を一つ指定できます。Turtle の出力はそれぞれ `owl:intersectionOf`、`owl:unionOf`、`owl:complementOf` です。
- `equivalent_to` に親や他の条件を併記した場合、推論による所属には定義全体の成立が必要です。`sub_class_of intersection_of(:A, :B)` は、所属済みの個体に A と B を要求する片方向の制約です。
- `intersection_of(:A, :B)` はどちらか一方への非所属が分かると反証できます。逆に `complement_of(intersection_of(:A, :B))` だけからは、どちらの条件が成立しないかは決まりません。A への所属も分かれば B への非所属を導けます。
- `some_values_from`、`all_values_from`、`min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` にも合成した式を指定できます。例えば `min_cardinality(:items, 2, is_a: intersection_of(:Coffee, :Plain))` には両条件を満たし、互いに別個体と証明できる商品が 2 個以上必要です。
- 匿名の式は `all_types` に追加されません。積集合・和集合・補集合の引数にプロパティ制約を直接書けます。

### クラス式にプロパティの条件を直接書く

[組み合わせの例](../examples/combinations.rb) では、豆を含む飲み物が季節商品か販促対象なら `badge` を提供します。

```ruby
concept :Special do
  equivalent_to intersection_of(:Drink, some_values_from(:items, is_a: :Bean),
                                union_of(:Seasonal, has_value(:promo, true)))
  def badge = "special"
end
```

`Special` への明示的な所属から `Drink` と豆の存在を導けます。どの豆かは選びません。季節商品への非所属も分かれば、残った枝から `promo = true` を導きます。`complement_of(has_value(:promo, true))` はその値の否定であり、未入力だけでは成立しません。存在・全称・個数・値・データ範囲の制約を組み合わせられます。複合式のあらゆる論理的帰結を列挙する機能はありません。

### 「店内または持ち帰り」と「店内ではない」を組み合わせる

名前付きの概念を `union_of`（和集合）と `complement_of`（補集合）で組み合わせられます。[注文方法の例](../examples/service.rb) では、店内注文と持ち帰り注文はどちらも `Order` に属します。

```ruby
concept :CafeOrder do
  equivalent_to union_of(:DineIn, :Takeaway)

  def receipt = "カフェの注文票"
end

concept :NotDineIn do
  equivalent_to complement_of(:DineIn)
end
```

店内注文と分かれば `CafeOrder` の注文票を出せます。逆に `CafeOrder` とだけ分かっている場合、候補に共通する `Order` は導けますが、店内用と持ち帰り用のどちらのメソッドも使えません。

```ruby
require_relative "examples/service"

world = ServiceDemo.new_world
before = world.reason
p before[:tea].receipt                 # "カフェの注文票"
p before[:coffee].is_a?(ServiceDemo::Cafe::Order)  # true
p before[:coffee].respond_to?(:pack)   # false

world[:coffee].assert_type!(:NotDineIn)
after = world.reason
p after[:coffee].pack                  # "持ち帰り用に包装"
puts after.explain_method(:coffee, :pack)

world[:coffee].retract_type!(:NotDineIn)
p world.reason[:coffee].respond_to?(:pack)  # false
p after[:coffee].pack                       # "持ち帰り用に包装"
```

- `union_of(:A, :B)` は少なくとも一方への所属を要求します。両方への所属も許されます。兼ねられない場合は `disjoint_with` を別に宣言します。候補が一つだけ残ればその型を導き、すべて除外されているのに和集合への所属が必要なら不整合です。
- `complement_of(:A)` には、排他関係や全称制約などによる非所属の証拠が必要です。`is_a?` が偽でも、未確定なら補集合に分類しません。補集合への所属を明示すれば、A の下位概念への所属も除外されます。
- `sub_class_of union_of(:A, :B)` は所属済みの個体の候補を制約します。A に属するだけではその概念に分類しません。`equivalent_to` で親や別の条件を併記した場合は、定義全体が必要です。逆にその概念への非所属から和集合への非所属を導くには、他の条件がすべて成立している必要があります。

Turtle には [OWL 2 の RDF 対応表](https://www.w3.org/TR/owl2-mapping-to-rdf/) に沿って `owl:unionOf` と `owl:complementOf` を出力します。引数に積集合・和集合・補集合も指定できます。候補ごとに仮定を置いてあらゆる帰結を探索する推論には対応していません。和集合の候補は Ruby の親モジュールや `children_of` の子には追加されません。

### 片方向の制約と値の推論

`sub_class_of` に `some_values_from`、`all_values_from`、`has_value`、`min_cardinality` を指定できます。[ラテの例](../examples/latte.rb) では、ラテに必要な材料と、看板ラテで使う特定のショットを分けて定義しています。

```ruby
concept :Latte do
  sub_class_of :Drink
  sub_class_of some_values_from(:ingredients, is_a: :Espresso)
end

concept :HouseLatte do
  sub_class_of :Latte
  sub_class_of has_value(:ingredients, :house_shot)
end
```

| 前提 | 推論結果 |
| --- | --- |
| `Drink` にエスプレッソが入っている | この事実だけから `Latte` は導けない |
| `Latte` で材料が未入力 | エスプレッソの存在は保証される。どのショットかは不明 |
| `Latte` の材料を空で閉鎖 | 必要なエスプレッソが存在できず `Onto::InconsistencyError` |
| `HouseLatte` で材料が未入力 | `ingredients` に `house_shot` が加わり、逆関係も成立 |

```ruby
require_relative "examples/latte"

world = LatteDemo.new_world
snapshot = world.reason
p world[:special].ingredients                       # nil
p snapshot[:special].ingredients.map(&:id)         # [:house_shot]
puts snapshot.value_evidence(:special, :ingredients, :house_shot).to_text
p snapshot[:other].is_a?(LatteDemo::Menu::Latte)   # false
```

必要条件は、明示・継承・推論のどの経路で所属した場合にも適用します。Turtle には `rdfs:subClassOf` の制約として出力します。同じ概念に `equivalent_to` があっても、この片方向の制約を同値定義の論理積には加えません。たとえば `equivalent_to has_value(:code, "house")` で分類された後に、必要な材料が推論されます。

### 全称制約で参照先の型を推論する

`all_values_from` に `is_a:` を指定できます。[図書リストの例](../examples/library.rb) では、`BookList` を「項目がすべて書籍であるコレクション」と定義します。

```ruby
require_relative "examples/library"

world = LibraryDemo.new_world
before = world.reason
puts before[:work].citation                    # 『銀河鉄道の夜』
p before[:featured].is_a?(LibraryDemo::Library::BookList)  # true
puts before.explain(:featured, :BookList)

world[:books].items = []
after = world.reason
p after[:work].respond_to?(:citation)          # false
p after[:books].is_a?(LibraryDemo::Library::HasBook)  # false
puts before[:work].citation                    # 『銀河鉄道の夜』
```

| 分かっていること | 導けること |
| --- | --- |
| `books` は `BookList` で、`items` に `work` を含む | 未閉鎖でも `work` は `Book`。書籍のメソッドが使える |
| `featured` は `Collection` で、閉鎖した `items` の全要素が `Book` | `featured` は `BookList`。閉鎖リストが空でも成立する |
| `books` は `BookList` で、既知の項目がない | 書籍が存在するかは未確定。書籍を一つ以上含む `HasBook` は導けない |

定義は `equivalent_to all_values_from(:items, is_a: :Book)` です。逆向きの推論では登録済みの個体にだけ型とその祖先を追加します。`Book` と排他的な `Film` が既知の項目なら、明示した `BookList` の制約と矛盾します。推論した型は保存や Turtle の明示事実には含まれません。

### 全称制約で参照先の非所属を推論する

すでに `DairyFree` に属するラテでは、材料の列挙が未完でも、既知の材料が `Dairy` に属さないと分かります。この証拠を、同じ材料を原料に使う別の個体の分類に利用できます。

```ruby
require_relative "examples/cafe"

w = CafeDemo::CafeOntology.new_world
w.individual(:latte, type: :DairyFree) { |d| d.ingredients = [:x] }
w.individual(:x, type: :Ingredient)
w.individual(:y, type: :Ingredient) do |m|
  m.made_from = [:x]
  m.close_property!(:made_from)
end
result = w.reason
p result[:y].all_types  # => [:Ingredient, :NonDairyIngredient]
puts result.explain(:y, :NonDairyIngredient)
puts result.explain_not(:x, :Dairy)
```

`x` 自身の原料は不明なので、`x` に `NonDairyIngredient` は付きません。`y` の原料を開くか、`latte` の明示型を撤回すると、次の推論で `y` からもこの型が外れます。`x` を `Dairy` と明示すると、材料の閉鎖に関係なく矛盾になります。

`all_values_from` には `is_a:` と `not_a:` のどちらか一方を指定します。対象はオブジェクトプロパティです。存在制約から未知の個体を生成する機能や一般の OWL 2 推論には対応していません。

### 指定した値を持つ条件

`has_value` は既知の値に指定した値が一つでも含まれれば成立します。個体参照では関係の推論で判明した参照も使います。たとえば、次の概念は試供品の価格と課金フラグの両方を確認します。

```ruby
concept :Product do
  property :price, type: :integer
  property :paid, type: :boolean
end

concept :FreeSample do
  sub_class_of :Product
  equivalent_to has_value(:price, 0)
  equivalent_to has_value(:paid, false)
end
```

整数、文字列、真偽値、個体 ID、語彙の語を指定できます。`false` と `0` は値として扱います。`nil` や配列を条件の値には指定できません。条件に合う値が見つからないときは原則として未確定です。`multiple: false` は Ruby 側の入力形式を指定するため、別の値が一つあっても反例にはなりません。

`has_value(:source, :farm)` では参照先が未登録でも、参照自体が分かれば成立します。`source` を閉じてあり、一覧が空か、列挙したすべての候補が `:farm` と別個体だと証明できる場合は反例です。すでにその概念に所属する個体では `Onto::InconsistencyError` になります。

逆向きには、所属済みの型の `has_value` が要求する値を `Snapshot` に追加します。`equivalent_to` と `sub_class_of` の両方が対象です。リテラルと語彙値も扱いますが、`include_narrower: true` で候補が複数ある場合は値を選びません。単一値指定のプロパティに複数の値が生じた場合は `ArgumentError` になります。

`snapshot.inferred_properties(id)` で追加分、`snapshot.value_evidence(id, prop, value)` で根拠を確認できます。推論値は検索と既定の SPARQL 結果に含まれます。編集用の Record、保存ファイル、Turtle の事実、入力検証プロファイルの値検査は明示した値を使います。

Turtle は一致候補が一つなら `owl:hasValue` を使います。下位語を含めて複数の候補があるときは、スキーマ定義時の語を `owl:oneOf` で列挙し、`owl:someValuesFrom` で表します。

### 存在制約

カフェの例では、エスプレッソを `CoffeeBean` として登録しています。そのため、エスプレッソを材料に含む飲み物には次の概念が成立します。

```ruby
concept :ContainsCoffee do
  sub_class_of :Drink
  equivalent_to some_values_from(:ingredients, is_a: :CoffeeBean)

  def coffee_badge
    "コーヒー入り"
  end
end
```

Turtle では存在制約を `owl:someValuesFrom` で表します。既知の型の必要条件が、同じプロパティで指定の型かその下位型の存在を保証していれば、別の概念の存在条件にも使えます。匿名の個体は生成しません。

### 参照先に和集合・補集合を指定する

`some_values_from` と `all_values_from` の `is_a:` に `union_of` または `complement_of` を指定できます。[飲み比べセットの例](../examples/tasting.rb) では次の条件を使います。

```ruby
concept :TastingBox do
  sub_class_of :Box
  equivalent_to all_values_from(:items, is_a: union_of(:Coffee, :Tea))
end

concept :HasDrinkChoice do
  sub_class_of :Box
  equivalent_to some_values_from(:items, is_a: union_of(:Coffee, :Tea))
end

concept :HasNonCoffee do
  sub_class_of :Box
  equivalent_to some_values_from(:items, is_a: complement_of(:Coffee))
end
```

`HasDrinkChoice` はコーヒーか紅茶が一つ入っていれば成立します。中身から `TastingBox` を導くには、列挙を閉じたうえで全商品が条件を満たす必要があります。空の箱を閉じると全称条件だけが成立します。`HasNonCoffee` には、コーヒーに属さないと証明できる商品が必要です。

逆に、すでに `TastingBox` と分かっていれば未閉鎖でも全称条件を既知の商品に適用できます。次の例では `:sample` にコーヒーか紅茶という条件が付きます。その時点で抽出ガイドを付けられますが、紅茶の淹れ方はまだ決まりません。

```ruby
require_relative "examples/tasting"

world = TastingDemo.new_world
before = world.reason
p before[:gift].brew_guide               # "抽出ガイド付き"
p before[:sample].respond_to?(:steep)    # false

world[:sample].assert_type!(:NoCoffee)
after = world.reason
p after[:sample].steep                   # "茶葉を蒸らす"
puts after.explain_method(:sample, :steep)

world[:sample].retract_type!(:NoCoffee)
p world.reason[:sample].respond_to?(:steep)  # false
p after[:sample].steep                       # "茶葉を蒸らす"
```

- 所属済みの型が `some_values_from` を要求し、閉鎖したリストで条件を満たせる個体が一つだけなら、その個体に条件を適用します。これは名前付き概念にも適用します。同一性が証明された ID はまとめ、未登録の ID は候補に残します。全候補に反例があれば不整合です。
- 商品の ID が分からなくても、「商品が一つ以上ある」と「すべてコーヒー以外」から `HasNonCoffee` の存在条件を導けます。条件のために架空の商品や参照を追加することはありません。
- `all_values_from(:items, is_a: complement_of(:Coffee))` は `all_values_from(:items, not_a: :Coffee)` と同じです。Turtle では `owl:someValuesFrom` と `owl:allValuesFrom` の対象に `owl:unionOf` や `owl:complementOf` の式を出力します。複合式を否定するときは `is_a: complement_of(intersection_of(:Coffee, :Plain))` のように指定します。

### 注文から商品を経由して豆の産地を調べる

オブジェクトプロパティの `some_values_from` と `all_values_from` の `is_a:` に、さらに `some_values_from` を書けます。[注文と豆の例](../examples/roasts.rb) では、途中の商品に専用の概念を定義せず、注文に二つのメソッドを追加します。

```ruby
concept :LocalOrder do
  sub_class_of :Order
  equivalent_to some_values_from(:items, is_a: some_values_from(:beans, is_a: :LocalBean))
end

concept :AllLocalOrder do
  sub_class_of :Order
  equivalent_to all_values_from(:items, is_a: some_values_from(:beans, is_a: :LocalBean))
end
```

ラテには地元産と輸入の豆、モカには地元産の豆を使います。ラテから地元産の豆にたどり着けば、注文の一覧が未閉鎖でも `LocalOrder` です。`AllLocalOrder` には商品の一覧を閉じ、各商品に地元産の豆が少なくとも一つあると示す必要があります。各商品の豆の一覧は開いたままで構いません。

```ruby
require_relative "examples/roasts"

world = RoastsDemo.new_world
puts world.reason[:order].origin_badge   # 地元産の豆を使った商品あり
world[:order].close_property!(:items)
before = world.reason
puts before[:order].local_menu           # 全商品に地元産の豆を使用

world[:mocha].beans = [:imported]
puts world.reason.explain_not(:order, :AllLocalOrder)  # モカの豆は未確定
world[:mocha].close_property!(:beans)
after = world.reason
puts after.explain_not(:order, :AllLocalOrder)         # 輸入の豆だけなので反例
p after[:order].respond_to?(:local_menu)               # false
puts after[:order].origin_badge                        # ラテが条件を満たす
puts before[:order].local_menu                         # 変更前の結果はそのまま
```

逆に、注文に `AllLocalOrder` を明示すると、既知の各商品に地元産の豆が必要になります。`LocalOrder` の場合は、閉鎖した商品の中で条件を満たせる候補が一つに絞られたときに、その商品に同じ条件がかかります。さらにその商品の豆も閉鎖され、候補が一つなら、その豆を `LocalBean` と推論できます。存在だけが分かる段階で個体や参照を作ることはありません。

### 商品ごとにすべての材料を調べる

オブジェクトプロパティの `is_a:` に `some_values_from` と `all_values_from` を組み合わせて複数段書けます。[注文と材料の例](../examples/pantry.rb) では「植物性の商品が少なくとも一つある」と「全商品で乳製品を使わない」を別々に判定します。

```ruby
concept :PlantOption do
  sub_class_of :Order
  equivalent_to some_values_from(:items, is_a: all_values_from(:ingredients, is_a: :Plant))
end

concept :DairyFreeOrder do
  sub_class_of :Order
  equivalent_to all_values_from(:items, is_a: all_values_from(:ingredients, not_a: :Dairy))
end
```

お茶の材料を閉じるだけで `PlantOption` を導けます。商品の一覧を閉じても、ラテの材料が未閉鎖なら `DairyFreeOrder` は未確定です。

```ruby
require_relative "examples/pantry"

world = PantryDemo.new_world
world[:tea].close_property!(:ingredients)
puts world.reason[:order].plant_option  # 材料がすべて植物性の商品あり

world[:order].close_property!(:items)
puts world.reason.explain_not(:order, :DairyFreeOrder)  # ラテの材料は未閉鎖
world[:latte].close_property!(:ingredients)
before = world.reason
puts before[:order].dairy_free_menu     # 全商品で乳製品不使用

world[:latte].ingredients = [:milk]
after = world.reason
puts after.explain_not(:order, :DairyFreeOrder)  # 牛乳が反例
p after[:order].respond_to?(:dairy_free_menu)    # false
puts after[:order].plant_option                  # お茶が条件を満たす
puts before[:order].dairy_free_menu              # 変更前の結果はそのまま
```

- 空の材料一覧を閉じると、どちらの内側の全称条件も成立します。材料の存在も必要なら、商品に `some_values_from` も指定します。商品が一つもない注文を閉じると、`DairyFreeOrder` だけが成立します。
- 注文に `DairyFreeOrder` を明示すると、一覧が未閉鎖でも、各商品の既知の材料が `Dairy` に属さないことが分かります。牛乳が一つでもあれば矛盾です。全称条件だけで新しい商品や材料が作られることはありません。
- 注文に `PlantOption` を明示し、商品をお茶とラテの 2 件で閉じたとします。牛乳を含むラテを候補から外せれば、お茶の各材料を `Plant` と推論します。どちらが該当するか絞れなくても、両方で使う材料は `Plant` です。片方だけの材料の型は保留します。
- 既知の型や参照元が同じか、より強い全称条件を保証する場合は、その根拠が使えます。例えば「材料はすべて植物性」なら、`Plant` と `Dairy` の排他性から「材料に乳製品を含まない」と分かります。既知の材料だけが植物性で、列挙が未閉鎖なら、この結論は得られません。

式の末端には概念名、`intersection_of`、`union_of`、`complement_of` を指定できます。`all_values_from` の `not_a:` は概念名専用です。末端に個数制約も指定できます。
