# 値の範囲と個数制約

## 価格の範囲や商品名の長さで分類する

整数の大小と文字列の長さを概念の条件に使えます。[価格の例](../examples/prices.rb) では、商品の価格に 500 円未満のものが一つでもあれば `Cheap` に分類します。

```ruby
concept :Cheap do
  sub_class_of :Product
  equivalent_to data_some_values_from(:price, lt: 500)

  def price_badge = "500円未満"
end

concept :BudgetMenu do
  sub_class_of :Product
  sub_class_of data_all_values_from(:price, gte: 0, lt: 500)
end
```

`data_some_values_from` は一つの値が指定した条件をすべて満たすと成立します。たとえば `gte: 300, lt: 500` に対して、価格が `[299, 500]` ならどちらも該当しません。存在条件を二つに分けると別々の値で満たせます。

`data_all_values_from` は未入力の値も含めて全値の範囲を制約します。価格が 480 円しか登録されていなくても、全価格が 500 円未満かどうかは未確定です。`BudgetMenu` に所属する商品に 550 円があれば `Onto::InconsistencyError` になります。全称条件だけでは価格の存在を導きません。

```ruby
require_relative "examples/prices"

world = PricesDemo.new_world
before = world.reason
p before[:latte].price          # [550, 480]
p before[:latte].price_badge    # "500円未満"
puts before.explain_method(:latte, :price_badge)  # 根拠に 480 が含まれる

world[:latte].price = [550, 500]
after = world.reason
p after[:latte].respond_to?(:price_badge)  # false
p after[:latte].print_label                # "短い商品名"
p before[:latte].price_badge               # "500円未満"
```

| プロパティ型 | 境界の指定 | 例 |
| --- | --- | --- |
| `:integer` | `gt`（超）、`gte`（以上）、`lt`（未満）、`lte`（以下） | `data_some_values_from(:price, gte: 300, lt: 500)` |
| `:string` | `min_length`、`max_length` または単独の `length`。文字数は Ruby の `String#length` で数える | `data_some_values_from(:label, min_length: 1, max_length: 4)` |

逆向きの推論では、値の存在が保証されればプロパティの `domain` を適用します。具体的な値は、存在条件と全称条件を合わせて候補が一つに決まったときだけ導きます。たとえば `FixedOffer` は `BudgetMenu` の一種で、498 円より高い価格が必要です。該当する整数は 499 だけなので、`before[:special].price` は `[499]` になります。入力データと保存する事実には書き戻しません。

`multiple: false` は入力の形を指定します。リテラルは `close_property!` の対象外です。入力済みの各値を検査したい場合はプロファイルの `min_value` などを使います。Turtle では [OWL 2 の RDF 対応表](https://www.w3.org/TR/owl2-mapping-to-rdf/) に従い、`owl:onDatatype` と `owl:withRestrictions` で範囲を表現します。

## リテラルの機能性と個数

```ruby
concept :Product do
  property :price, type: :integer, functional: true
  property :label, type: :string
end

concept(:Priced) { equivalent_to data_exact_cardinality(:price, 1) }
concept(:SeveralLabels) { equivalent_to data_min_cardinality(:label, 2) }
concept(:SingleLabel) { equivalent_to data_max_cardinality(:label, 1) }
```

整数、文字列、真偽値は異なる値を数えます。同じ文字列を 2 回登録しても下限は 1 です。既知の値が一つだけでは上限 1 を証明できません。`functional: true` は値が最大一つであることを公理として宣言するので、価格が 480 円なら `Priced` に属し、同時に 500 円も成立すれば不整合です。`multiple: false` は代入時の配列を拒否する指定です。

型が要求する最小・最大個数、存在制約、全称制約による有限の整数範囲、真偽値の上限 2 も判定に使います。リテラルを `close_property!` で閉じることはできません。個数はプロパティ全体について数えます。[OWL 2 の RDF 対応表](https://www.w3.org/TR/owl2-mapping-to-rdf/) に従い `owl:FunctionalProperty`、`owl:minCardinality`、`owl:maxCardinality`、`owl:cardinality` を出力します。

## 候補と必要数から値を確定する

[注文の例](../examples/forced_values.rb) は `ruby -Ilib examples/forced_values.rb` で実行できます。

```ruby
require_relative "examples/forced_values"

w = ForcedValuesDemo.world
before = w.reason
before[:order].receipt                          # => "支払い済み"
before[:order].price                            # => [499, 500]
before[:order].main_buyer.id                    # => :aya
before.classify_value(:order, :buyer, :bob)     # => :refuted

w.retract_not!(:order, :paid, false)
after = w.reason(previous: before)
after.classify_value(:order, :paid, true)       # => :unknown
after[:order].respond_to?(:receipt)              # => false
before[:order].receipt                           # => "支払い済み"
```

- 支払い状態は真偽値をちょうど一つ持ちます。`false` を否定すると `true` が確定し、`Paid` のメソッドを使えます。両方を否定すると不整合です。値の存在が保証されていなければ、両方の否定と値がない状態は両立します。
- 価格は 499〜501 の整数で、異なる値が最低二つ必要です。501 を否定すると 499 と 500 が確定します。全称制約はすべての値を絞り込み、存在制約はその条件を満たす値だけを絞り込みます。候補を数えられるのは真偽値、両端が定まる整数区間、空文字列だけを許す文字数条件です。
- 主購入者 `main_buyer` は必須で、上位の `buyer` は最大一人です。既知の購入者が `:aya` なので、主購入者も `:aya` です。`:bob` が別人だと証明できるため、購入者が `:bob` であることを否定できます。ID の違いだけなら未確定です。

推論した値は `snapshot.value_evidence`、否定の根拠は `snapshot.negative_evidence` で確認できます。推論で補った値や否定は明示事実の Turtle に追加されません。

## 追加商品とセット注文の個数を推論する

[セット注文の例](../examples/party_set.rb) を `ruby -Ilib examples/party_set.rb` で実行できます。`extras` は `items` の下位プロパティで、追加商品はすべて注文商品に含まれます。

```ruby
require_relative "examples/party_set"

w = PartySetDemo::Menu.new_world
w.individual(:aya)
w.individual(:bob)
w.assert_different!(:aya, :bob)
order = w.individual(:order, type: [:Order, :NeedsExtra])
order.buyer = :aya
order.items = [:coffee, :cake]
order.assert_not!(:extras, :coffee)
w.reason.classify_value(:order, :extras, :cake)  # => :unknown
order.close_property!(:items)
w.reason.property_value(:order, :extras)         # => [:cake]
```

`NeedsExtra` は追加商品を最低 1 個要求します。注文商品を閉じると、コーヒーを除いた残りの候補はケーキだけです。ケーキも否定すると不整合になります。追加商品が最低 2 個必要で、否定がなく、候補が 2 個に限られるなら、両方が追加商品で互いに別個体だと分かります。同一と判明した別名は 1 個として数えます。

未閉鎖でも、追加商品が最低 2 個必要で、注文商品に追加商品ではないコーヒーが含まれていれば、注文商品は最低 3 個です。未知の商品の ID は作りません。

```ruby
w.individual(:party, type: :PartySet)
s = w.reason
s.classify(:party, :LargeOrder)  # => :entailed
s[:party].shipping               # => :free
s.classify_value(:bob, :orders, :order)  # => :refuted
puts s.explain(:party, :LargeOrder)
```

`PartySet` は飲み物が最低 2 個、ケーキが最低 1 個必要です。`Drink` と `Cake` は排他的なので合計は最低 3 個です。上限が 2 個なら不整合になります。飲み物とホットドリンクのように同じ商品が両方に該当し得る場合は、その二つの下限を足しません。

購入者の上限も逆向きに確認できます。`buyer` が最大 1 人で、購入者が `:aya` と分かり、`:bob` が別人なら、`s.classify_value(:bob, :orders, :order)` は `:refuted` です。別人と証明できなければ `:unknown` です。推論した参照や否定は明示事実の Turtle に追加されません。

## 個数から商品の型を推論する

[メニューの例](../examples/menu_bounds.rb) は `ruby -Ilib examples/menu_bounds.rb` で実行できます。次の注文では、商品が最大 2 個で、飲み物が最低 2 個必要です。商品一覧を閉じていなくても、すべての商品が飲み物だと分かります。

```ruby
require_relative "examples/menu_bounds"

w = MenuBoundsDemo::Menu.new_world
w.individual(:x)
order = w.individual(:order, type: [:TwoDrinks, :MaxTwo])
order.items = [:x]
before = w.reason
before.classify(:order, :OnlyDrinks)  # => :entailed
before[:x].serve                      # => :pour

order.retract_type!(:MaxTwo)
after = w.reason(previous: before)
after.classify(:x, :Drink)           # => :unknown
after[:x].respond_to?(:serve)        # => false
before[:x].serve                     # => :pour
```

同じ例で `Drink` と `Cake` は排他的です。次の組み合わせも、商品 ID がすべて分かる前に判定できます。

| 注文の条件 | 導けること |
| --- | --- |
| 商品は最大 3 個、飲み物は最低 2 個 | 飲み物以外は最大 1 個なので、ケーキも最大 1 個です。ケーキがあるかは未確定です。 |
| 商品は最低 3 個、すべて飲み物かケーキ、ケーキは最大 1 個 | 飲み物は最低 2 個です。和集合の条件を外すと、ほかの商品があり得ます。 |
| 商品は最低 3 個、飲み物とケーキはそれぞれ最大 1 個 | 全商品が飲み物かケーキという条件は反証されます。その条件も要求すると不整合です。 |
| 商品は最大 3 個、飲み物は最低 2 個、ケーキは最低 1 個 | 全商品が飲み物かケーキです。個々の商品の型はどちらかに絞れるまで未確定です。 |

この計算では、型を指定した個数制約に加え、登録済みの商品の型と相異性も下限の根拠になります。複数の型の下限を足すには、対象が互いに排他的である証拠が必要です。和集合から一つの型の下限を求めるときは、残りの候補をすべて覆う上限が必要です。推論した型や制約は明示事実の Turtle に追加されません。

## 有料品と特典の個数から、品物の扱いを決める

[ギフトセットの例](../examples/gift_set.rb) では、`paid_items`（有料品）と `gifts`（特典）はどちらも `items` の下位プロパティです。同じ注文で同じ品物を両方に含めることはできないと `disjoint_with` で宣言しています。

```ruby
require_relative "examples/gift_set"

w = GiftSetDemo::Shop.new_world
w.individual(:coffee)
order = w.individual(:order, type: %i[TwoPaid OneGift MaxThree])
order.items = [:coffee]
s = w.reason
s.classify(:order, :Large)                 # => :entailed （最低 3 個）
s.classify(:order, :LimitedGift)           # => :entailed （特典は最大 1 個）
s.classify_value(:order, :gifts, :coffee)  # => :unknown

order.assert_not!(:paid_items, :coffee)
before = w.reason
before.classify_value(:order, :gifts, :coffee)  # => :entailed
puts before.value_evidence(:order, :gifts, :coffee).to_text

order.retract_not!(:paid_items, :coffee)
after = w.reason(previous: before)
after.classify_value(:order, :gifts, :coffee)   # => :unknown
before.property_value(:order, :gifts)           # => [:coffee]
```

有料品が最低 2 個、特典が最低 1 個で、全体の上限 3 個に達します。コーヒーが有料品から外れると、残る候補は特典だけです。上限がなければ、どちらにも属さない品物かもしれません。おすすめ商品（`featured`）は有料品と重なり得るため、同じようには足せません。

同じ例の `drinks` は値域（`range`）が `Drink` です。飲み物が最低 2 個なら、ID が未登録でも注文には最低 2 個の `Drink` が必要です。さらに商品が最大 2 個なら、既知の商品はすべて `drinks` に含まれ、登録済みの個体で `Drink#serve` が使えます。推論のために架空の ID を作ることはありません。

## 飲み物だけに個数制限がある注文

[飲み物の特典の例](../examples/drink_offer.rb) では、有料品と特典が排他的です。有料の飲み物が最低 2 杯で、飲み物全体が最大 2 杯なら、無料の飲み物を追加する余地はありません。ケーキは飲み物の上限に含めません。

```ruby
require_relative "examples/drink_offer"

w = DrinkOfferDemo::Shop.new_world
order = w.individual(:order, type: %i[Order TwoPaidDrinks MaxTwoDrinks])
w.individual(:cake, type: :Cake)
w.individual(:coffee, type: :Coffee)
order.gifts = [:cake]
order.items = [:coffee]
before = w.reason
before.classify(:order, :NoFreeDrink)          # => :entailed
before.classify_value(:order, :gifts, :cake)   # => :entailed
before.classify_value(:order, :paid, :coffee)  # => :entailed

order.retract_type!(:MaxTwoDrinks)
order.assert_type!(:FreeDrink)
after = w.reason(previous: before)
after.classify(:order, :ThreeDrinks)           # => :entailed
after.classify_value(:order, :paid, :coffee)   # => :unknown
```

上限を残したまま特典に飲み物を要求すると、最低 3 杯が必要になり、`reason` は `Onto::InconsistencyError` を送出します。同じ例で `both` は `paid` と `gifts` の両方の下位プロパティです。値を一つも持てないため、値を必須とする `NeedBoth` は `Shop.unsatisfiable_concepts` に含まれます。

`beverages` の `range: :Drink` は未登録の値にも適用されます。そのため `all_values_from(:beverages, is_a: :Drink)` は未閉鎖でも成立します。飲み物が存在するかは別の条件です。この全称制約だけで概念を定義すると、飲み物を注文していない個体にもその型が付きます。対象を注文だけに限るには親に `Order` を指定します。

## 最小個数制約

`min_cardinality(:ingredients, 2)` は、材料のうち互いに別個体だと確認できるものが少なくとも二つあれば、未閉鎖でも成立します。既知の型の必要条件が同じかそれ以上の最小個数を保証する場合も成立します。存在制約は最小個数 1 を保証します。対象はオブジェクトプロパティで、個数には 0 以上の整数を指定します。

```ruby
concept :Blend do
  sub_class_of :Drink
  equivalent_to min_cardinality(:ingredients, 2)

  def blend_badge
    "材料2種以上"
  end
end
```

`world.assert_different!(:espresso, :oat_milk)` で二つの ID が別個体だと明示でき、`world.retract_different!(:espresso, :oat_milk)` で撤回できます。相異性は対称で、双方が排他的な型に属すると判明した場合にも成立します。未登録の ID は個体への参照として扱い、型による相異性の推論にはその型が判明するまで使いません。

次の場合も別個体だと分かります。

- 一方は `Dairy` に属し、他方は全称制約により `Dairy` に属さない。
- 一方は `NonDairyIngredient` に属し、他方は原料に乳製品を含む。
- 一方は原料を空で閉じていて、他方は原料がある。

最小個数が 2 のときは、特定の二者を区別できなくても、候補すべてを同一とすると閉鎖に矛盾する証拠を使えます。閉鎖の判定内で別の閉鎖を再帰的にたどることはありません。

閉鎖した候補の ID が必要数より少なければ反例です。候補が十分あっても相異性の証拠が不足していれば未確定です。三つ以上を数えるには、選んだすべての組について相異性が必要です。Turtle は制約を `owl:minCardinality`、明示した相異性を `owl:differentFrom` で表します。

## 上限と厳密個数

`max_cardinality(:items, 2)` と `exact_cardinality(:items, 2)` を `equivalent_to` と `sub_class_of` に指定できます。対象はオブジェクトプロパティで、個数は 0 以上の整数です。

[注文の例](../examples/orders.rb)では、商品が 2 個以下の注文を `SmallOrder`、ちょうど 2 個の注文を `PairOrder` と定義します。ラテとケーキの ID を二つ登録した段階では、個数は確定しません。

| 商品の情報 | 2 個以下 | ちょうど 2 個 |
| --- | --- | --- |
| 2 ID、未閉鎖、相異性が不明 | 未確定 | 未確定 |
| 2 ID で閉鎖、相異性が不明 | 成立 | 未確定 |
| 2 ID で閉鎖、別個体と証明済み | 成立 | 成立 |
| 3 個が互いに別個体と証明済み | 反例 | 反例 |

```ruby
require_relative "examples/orders"

world = OrdersDemo.new_world
before = world.reason
before[:order].is_a?(OrdersDemo::Shop::SmallOrder)  # => true
before[:order].respond_to?(:offer)                  # => false
puts before.explain_not(:order, :PairOrder)

world.assert_different!(:latte, :cake)
after = world.reason
after[:order].offer                                 # => "ペア割引"
puts after.explain_method(:order, :offer)
```

上限は閉鎖、所属する型の必要条件、または `functional` で証明できます。上位プロパティの上限は下位にも適用します。厳密個数には同じ数の下限と上限が必要です。型が値の存在だけを保証する場合、架空の ID は作りません。Turtle では上限を `owl:maxCardinality`、厳密個数を `owl:cardinality` で表します。

## セットの中で飲み物だけを数える

個数制約に `is_a:` を指定できます。[セットメニューの例](../examples/sets.rb) では、デザートの数にかかわらず飲み物がちょうど 2 杯なら割引を適用します。

```ruby
concept :DrinkPair do
  sub_class_of :SetMenu
  equivalent_to exact_cardinality(:items, 2, is_a: :Drink)

  def coupon = "ドリンク2杯割引"
end
```

ラテと紅茶は互いに別個体で、ラテは `Drink` の下位概念です。ケーキは `Drink` と排他的な `Dessert` です。リポジトリのルートから `ruby -Ilib` で試せます。

```ruby
require_relative "examples/sets"

world = SetsDemo.new_world
open_set = world.reason
open_set[:set].is_a?(SetsDemo::Menu::EnoughDrinks)  # => true
open_set[:set].respond_to?(:coupon)                 # => false

world[:set].close_property!(:items)
before = world.reason
before[:set].coupon                                # => "ドリンク2杯割引"
puts before.explain_method(:set, :coupon)

world[:cake].retract_type!(:Dessert)
after = world.reason
after[:set].respond_to?(:coupon)                   # => false
puts after.explain_not(:set, :DrinkPair)
before[:set].coupon                                # => "ドリンク2杯割引"
```

| 条件 | 成立の根拠 |
| --- | --- |
| `min_cardinality(:items, 2, is_a: :Drink)` | 互いに別個体の飲み物が 2 個以上ある。未閉鎖でも成立 |
| `max_cardinality(:items, 2, is_a: :Drink)` | 閉鎖した一覧に飲み物の候補が 2 個以下しかない、または上限を保証する制約がある |
| `exact_cardinality(:items, 2, is_a: :Drink)` | 下限と上限の両方が成立 |

型が未確定の値は下限の証拠に使えず、上限の候補には残ります。ケーキの型を撤回すると、3 点目が飲み物である可能性を排除できません。同一性が分かった別名は 1 個として数えます。下位概念や下位プロパティの下限は上位でも成立し、上限は上位から下位へ適用できます。

所属済みの型の必要条件から、参照先についても推論します。

- 飲み物が 2 杯以上必要で、閉鎖した一覧に飲み物の候補が 2 点しかなければ、両方とも飲み物で互いに別個体です。
- 飲み物の上限が 1 杯なら、既知の 2 杯の ID は同一個体を指します。既知の飲み物と別個体だと分かる他の値は、飲み物から除外されます。
- 上限が 2 杯で別々の 2 杯が確定済みなら、別の飲み物 ID もそのどちらかを指します。片方と別個体なら他方と同一です。両方がラテなら、どちらか特定できなくてもラテに分類できます。

型で対象を絞る個数制約はオブジェクトプロパティに使えます。Turtle では [OWL 2 の RDF 対応表](https://www.w3.org/TR/owl2-mapping-to-rdf/) に従って `owl:onClass` と `owl:minQualifiedCardinality`、`owl:maxQualifiedCardinality`、`owl:qualifiedCardinality` を組み合わせます。型を省略した場合は全体を数えます。

## コーヒーと紅茶を合わせて 2 杯なら割引する

`min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` に `union_of` と `complement_of` を指定できます。[割引の例](../examples/flights.rb) では、コーヒーと紅茶の両方に属するブレンド 1 杯も、合わせて 1 杯と数えます。

```ruby
concept :BrewPair do
  sub_class_of :Tray
  equivalent_to exact_cardinality(:items, 2, is_a: union_of(:Coffee, :Tea))

  def pair_discount = "コーヒー・紅茶の2杯割引"
end

concept :TwoNonSweets do
  sub_class_of :Tray
  equivalent_to min_cardinality(:items, 2, is_a: complement_of(:Sweet))

  def share_card = "菓子以外が2点以上"
end
```

コーヒー、ブレンド、ケーキの 3 点を閉鎖し、最初の 2 点は別個体と明示しています。ケーキが菓子だと分かれば飲み物から除外できます。菓子という型を撤回すると、3 杯目があるかもしれないため割引が外れます。最初の 2 点が菓子ではないことは引き続き証明できます。

```ruby
require_relative "examples/flights"

world = FlightsDemo.new_world
before = world.reason
p before[:tray].pair_discount   # "コーヒー・紅茶の2杯割引"
puts before.explain_method(:tray, :pair_discount)

world[:cake].retract_type!(:Sweet)
after = world.reason
p after[:tray].respond_to?(:pair_discount)  # false
p after[:tray].share_card                   # "菓子以外が2点以上"
p before[:tray].pair_discount               # "コーヒー・紅茶の2杯割引"
```

- 和集合の下限には、どちらの型かが未確定でも、そのいずれかに必ず属すると分かる個体を使えます。両方に属する個体や同一性が証明された別名を重複して数えません。各型の上限の合計は和集合の上限として使えます。下限は単純には足せません。
- 補集合の下限には、元の型への非所属を証明できる個体が必要です。元の型が未確定なら上限の候補に残ります。
- 閉鎖した候補の数が必要数と一致すれば、各候補に条件を適用して相異性を導きます。上限に達した場合、上限を満たす全員と別個体だと証明できる値は対象外です。和集合なら各型から除外され、補集合なら元の型に属します。たとえば `sub_class_of max_cardinality(:items, 0, is_a: complement_of(:Sweet))` は既知の各商品に `Sweet` を与えます。

Turtle には `owl:onClass` の対象として `owl:unionOf` や `owl:complementOf` の式を出力します。式の引数は名前付き概念に限ります。

## 注文の中に飲み物がちょうど 2 杯のセットがあるか調べる

`some_values_from` と `all_values_from` の `is_a:` に `min_cardinality`、`max_cardinality`、`exact_cardinality` を指定できます。[セット注文の例](../examples/bundles.rb) では、各セットの中で `Drink` に属する個体だけを数えます。

```ruby
concept :GroupOrder do
  sub_class_of :Order
  equivalent_to some_values_from(:sets, is_a: min_cardinality(:contents, 2, is_a: :Drink))
end

concept :PairOrder do
  sub_class_of :Order
  equivalent_to some_values_from(:sets, is_a: exact_cardinality(:contents, 2, is_a: :Drink))
end

concept :SmallOrder do
  sub_class_of :Order
  equivalent_to all_values_from(:sets, is_a: max_cardinality(:contents, 2, is_a: :Drink))
end
```

お茶、コーヒー、ケーキを一つのセットに登録しています。ケーキの型 `Snack` は `Drink` と排他的です。お茶とコーヒーは ID が異なるだけでは 2 杯と数えません。

```ruby
require_relative "examples/bundles"

world = BundlesDemo.new_world
puts world.reason.explain_not(:order, :GroupOrder)  # 相異性が未確定
world.assert_different!(:tea, :coffee)
puts world.reason[:order].group_offer              # 飲み物が2杯以上のセットあり

world[:combo].close_property!(:contents)
puts world.reason[:order].pair_offer               # 飲み物がちょうど2杯のセットあり
world[:order].close_property!(:sets)
before = world.reason
puts before[:order].small_menu                     # どのセットも飲み物は2杯まで

world.retract_different!(:tea, :coffee)
world.assert_same!(:tea, :coffee)
after = world.reason
puts after.explain_not(:order, :PairOrder)         # 飲み物は最大1杯
puts after[:order].small_menu                      # 上限は引き続き成立
puts before[:order].pair_offer                     # 変更前の結果はそのまま
```

- **下限と上限**　異なる飲み物を 2 杯確認すれば、未閉鎖でも下限を満たします。厳密個数には上限の根拠も必要です。ケーキの型が不明なら、セットを閉じても 3 杯目の可能性が残ります。
- **逆向きの推論**　`PairOrder` を明示し、注文を 1 セットで閉じ、さらに中身を 2 個体で閉じると、どちらも `Drink` で互いに別個体だと分かります。逆に両者の同一性も明示すると矛盾です。閉鎖がなくても正の下限から `contents` の `domain` である `Bundle` は導けます。未知の飲み物の ID は生成しません。
- **該当するセットを特定できない場合**　例えば注文を A と B の 2 セットで閉じ、A の中身を `[x, y]`、B を `[x, y, z]` で閉じます。`GroupOrder` ならどちらかに飲み物が 2 杯以上あります。A は最大 2 杯で、B は A より最大 1 杯しか増えないため、少なくとも一方はちょうど 2 杯です。どちらか一方を選ばずに `PairOrder` を導きます。この判定では、閉鎖した候補をたどり、新たに含まれ得る値が各段階で高々 1 個かを調べます。

## 条件を満たす飲み物を数える

`min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` に、存在制約、全称制約、個数制約を指定できます。[トレイの例](../examples/trays.rb) では、内側の条件を飲み物ごとに判定し、外側で該当する飲み物を数えます。1 杯にコーヒーが 2 ショット入っていても、コーヒー入りの飲み物は 1 杯です。

```ruby
concept :CoffeePair do
  sub_class_of :Tray
  equivalent_to min_cardinality(:cups, 2, is_a: some_values_from(:ingredients, is_a: :Coffee))

  def pair_offer = "コーヒー入りが2杯以上"
end

concept :PlantDuo do
  sub_class_of :Tray
  equivalent_to exact_cardinality(:cups, 2, is_a: all_values_from(:ingredients, is_a: :Plant))
end

concept :DoubleShotTray do
  sub_class_of :Tray
  equivalent_to min_cardinality(:cups, 1, is_a: exact_cardinality(:ingredients, 2, is_a: :Coffee))
end
```

```ruby
require_relative "examples/trays"

world = TraysDemo.new_world
world.reason.classify(:tray, :CoffeePair)  # => :unknown
world.assert_different!(:hot, :iced)
world.reason[:tray].pair_offer             # => "コーヒー入りが2杯以上"

[:hot, :iced].each { |cup| world[cup].close_property!(:ingredients) }
world[:tray].close_property!(:cups)
before = world.reason
before.classify(:tray, :PlantDuo)          # => :entailed
before.classify(:tray, :DoubleShotTray)    # => :entailed

world[:iced].ingredients = [:milk]
after = world.reason
after.classify(:tray, :CoffeePair)         # => :refuted
after.classify(:tray, :Light)              # => :entailed（コーヒー入りが高々 1 杯）
after[:tray].respond_to?(:pair_offer)      # => false
before[:tray].respond_to?(:pair_offer)     # => true
```

- **相異性と閉鎖**　ショット同士の相異性と、飲み物同士の相異性は別々に検査します。コーヒーが一つあれば材料の一覧が開いていても存在条件を満たします。トレイだけを閉じても各飲み物の材料は閉じません。未登録や判定が未確定の飲み物は上限の候補に残ります。
- **全称条件**　材料を空で閉じると「すべて植物由来」は成立します。材料の存在も要求する場合は、存在条件も定義した名前付き概念を用意して数えます。
- **下限からの推論**　コーヒー入りが 2 杯以上と分かり、トレイを 2 杯で閉じた場合、両者は別個体で、どちらにもコーヒーが必要です。材料の ID は生成しません。
- **上限からの推論**　コーヒー入りが高々 1 杯なら、コーヒー入りと分かった 1 杯とは別個体の飲み物にコーヒーは入れられません。相異性が未確定で両方がコーヒー入りなら、両者は同一個体です。「ちょうど 2 個」を否定できても、他の根拠がなければ 1 個以下と 3 個以上のどちらかは決まりません。

各段階でオブジェクトプロパティを使います。`is_a:` は省略でき、概念名、積集合、和集合、補集合も指定できます。Turtle では `owl:onClass` の対象に内側の `owl:Restriction` を出力します。リテラルの個数や `has_value` を直接 `is_a:` に指定する構文は対象外です。
