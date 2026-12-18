# プロパティと同一性

## プロパティ

| 宣言 | 値 | 閉鎖 |
| --- | --- | --- |
| `property :ingredients, multiple: true` | 個体 ID の配列。個体オブジェクトも代入時に ID に変換 | 可 |
| `property :supplier, type: :object` | 個体参照。型の省略時もこの扱い | 可 |
| `property :price, type: :integer` | 整数 | 不可 |
| `property :note, type: :string` | 文字列 | 不可 |
| `property :available, type: :boolean` | 真偽値 | 不可 |

`multiple: true` は単一値も配列に変換し、`multiple: false` は配列を拒否します。省略時は与えた形を保ちます。`id` や `all_types` など既存の公開メソッドと同じプロパティ名は使えません。

## 主材料から商品の由来をたどる

オブジェクトプロパティに階層、対称性、連鎖を指定できます。[原料の例](../examples/origins.rb)では、主材料を材料の一種として扱い、材料の原料から商品の由来を推論します。

```ruby
property_chain [:ingredients, :made_from], implies: :derived_from

concept :Product do
  property :main_ingredients, multiple: true, sub_property_of: :ingredients
  property :ingredients, multiple: true, domain: :Product, range: :Ingredient
  property :derived_from, multiple: true, inverse_of: :source_for
  property :pairs_with, multiple: true, symmetric: true
end
```

ラテの主材料はオーツミルクで、オーツミルクの原料はオーツ麦です。クッキーにはラテが合うと登録しました。リポジトリのルートから `ruby -Ilib` で試せます。

```ruby
require_relative "examples/origins"

world = OriginsDemo.new_world
before = world.reason
latte = before[:latte]
latte.ingredients.map(&:id)     # => [:oat_milk]
latte.derived_from.map(&:id)    # => [:oats]
latte.pairs_with.map(&:id)      # => [:cookie]
latte.grain_badge               # => "オーツ麦由来"
proof = before.relation_evidence(:latte, :derived_from, :oats)
puts proof.to_text
puts proof.to_mermaid

world[:latte].main_ingredients = []
world.reason[:latte].respond_to?(:grain_badge)  # => false
latte.grain_badge                               # => "オーツ麦由来"
```

- `sub_property_of` には上位の名前を Symbol または配列で指定します。主材料は材料に含まれます。材料という情報だけでは主材料かどうかは分かりません。`schema.super_properties_of(:main_ingredients)` は自身とすべての上位の名前を Set で返します。
- `symmetric: true` は同じ関係を逆向きにも導きます。別名の逆関係を表す `inverse_of` と併用できます。
- `property_chain` は 2 個以上の関係を指定順にたどり、始点と終点を `implies:` の関係で結びます。スキーマ直下でも概念内でも定義でき、スキーマ全体に適用します。`schema.property_chains` は経路と結論の組の配列です。

新しい辺は他の規則の入力にもなります。同じ辺は一度だけ登録するため、循環があっても停止します。未登録の ID も経路の途中に使えますが、個体は自動登録しません。Turtle には `rdfs:subPropertyOf`、`owl:SymmetricProperty`、`owl:propertyChainAxiom` を出力します。推論で得た辺は明示した事実に追加しません。

型の必要条件により主材料が 2 種類以上と分かれば、具体的な ID が不明でも材料全体が 2 種類以上と分かります。`some_values_from` の存在も上位へ引き継ぎます。主材料を閉じても材料全体の列挙が完全とは限りません。逆に材料全体を空で閉じると、主材料を必要とする型と矛盾します。

## 逆関係と推移関係

[地域の例](../examples/regions.rb)では「京都は関西にある」「日本は関西を含む」の二つを登録します。`inverse_of` から「関西は日本にある」が分かり、`transitive: true` から「京都は日本にある」が分かります。国に属する地域は `InsideCountry` に分類され、`country_badge` が使えます。

```ruby
concept :Region do
  property :located_in, multiple: true, inverse_of: :contains, transitive: true
  property :contains, multiple: true
end
```

リポジトリのルートで `ruby -Ilib` を使って次の例を実行できます。

```ruby
require_relative "examples/regions"

world = RegionsDemo.new_world
before = world.reason
before[:kyoto].located_in.map(&:id)        # => [:kansai, :japan]
before[:kyoto].country_badge               # => "国内"
before.records[:kyoto].props[:located_in]  # => [:kansai]
before.inferred_properties(:kyoto)         # => { located_in: [:japan] }
puts before.relation_evidence(:kyoto, :located_in, :japan).to_text

world[:japan].contains = []
change = before.diff(world.reason)[:kyoto]
change.changed_inferred_properties[:located_in]  # => [[:japan], nil]
change.removed_methods                           # => [:country_badge]
before[:kyoto].country_badge                     # => "国内"
```

`world.reason` は関係を推論してから型を判定し、`has_value` で値が増えれば関係と型を再び推論します。投影した個体の参照、`subjects`、公理の判定には推論した関係も含みます。`property_value(:kyoto, :located_in)` は同じ参照を ID で返します。`relation_evidence` は明示または推論した関係の根拠を返し、関係が分からなければ `nil` を返します。入力データの検証と `changed_properties` は明示した値を使います。

- 逆関係の両方をオブジェクトプロパティとして宣言します。`inverse_of` は片側の指定で双方向に効きます。各プロパティに指定できる相手は一つで、自分自身も指定できます。
- 推移関係では一歩以上の経路をたどります。循環があれば自分自身も参照先になります。明示した値の後に、新たに判明した ID を重複なく名前順に加えます。未登録の ID は Symbol のままです。
- 複数の参照先があり得る場合は `multiple: true` を推奨します。`multiple: false` で推論後に複数の ID があると `ArgumentError` になります。
- 閉鎖した一覧が空なら、新たな参照は矛盾です。一覧が空でなければ、新しい ID が列挙済みの全候補と別個体だと証明できたときに `Onto::InconsistencyError` になります。ID の違いだけでは別個体とみなしません。候補が一つに確定しているときは、追加の参照先もその候補と同一だと推論します。

Turtle では逆関係を `owl:inverseOf`、推移関係を `owl:TransitiveProperty` で表します。OWL 2 DL では連鎖の定義に正則性が必要です。推移プロパティや連鎖の結論など、非単純なプロパティには個数制約、`functional: true`、`inverse_functional: true`、非反射性、非対称性、プロパティの排他性を指定できません。Onto はこれらの [OWL 2 DL の制約](https://www.w3.org/TR/owl2-syntax/#Global_Restrictions_on_Axioms_in_OWL_2_DL)を検査しません。

## 朝番に入らないことを明示する

特定の値を否定できます。[シフトの例](../examples/shifts.rb) では、朝番を担当する人にだけ `Opener` の `duty` メソッドが付きます。彩の朝番は明示的に否定します。圭は朝番に入れないと登録されているので、担当と勤務不可の排他性から朝番の担当を否定できます。

```ruby
require_relative "examples/shifts"

world = ShiftsDemo.new_world
before = world.reason
before.classify_value(:aya, :assigned, :morning)   # => :refuted
before.classify_value(:aya, :assigned, :evening)   # => :unknown
before.classify(:kei, :Opener)                     # => :refuted
puts before.negative_evidence(:kei, :assigned, :morning).to_text

world.retract_not!(:aya, :assigned, :morning)
world.reason.classify(:aya, :Opener)               # => :unknown
world[:aya].assigned = :morning
world.reason[:aya].duty                            # => "開店準備"
before[:aya].respond_to?(:duty)                    # => false
```

`world.assert_not!(:aya, :assigned, :morning)` と `world[:aya].assert_not!(:assigned, :morning)` は同じ宣言です。登録済みの主語に対して、個体参照、語彙の語、整数、文字列、真偽値を一つずつ否定できます。他の値は未確定のままで、列挙を閉じる必要はありません。撤回するのは明示した否定だけです。別の根拠から否定できる場合は撤回後も `:refuted` です。

| 宣言 | 推論されること |
| --- | --- |
| `property :can_cover, reflexive: true` | すべての個体が自身を指す。宣言を置いた概念の外にも適用する |
| `property :replaces, irreflexive: true` | 自身を指せない。参照があれば両端は別個体 |
| `property :mentors, asymmetric: true` | 彩が圭を指せば、圭から彩への参照を否定できる。自己参照も禁止 |
| `property :assigned, disjoint_with: :unavailable` | 同じ人の同じシフトが担当と勤務不可の両方に入ると矛盾する |
| `disjoint_properties :p, :q, :r` | スキーマ内で列挙したプロパティを全組合せで排他にする |

反射性・非反射性・非対称性は個体参照専用です。排他性は同じ値型のプロパティ間で指定し、語彙を使う場合は同じ語彙を指定します。排他なプロパティで始点が同じなら終点の個体は別個体、終点が同じなら始点は別個体です。こうして得た相異性も個数制約の判定に使います。

否定は別名、逆関係、対称関係、上位から下位のプロパティに伝わります。連鎖の結論を否定しても途中のどの辺が成立しないかは決められません。推論後に同じ事実の肯定と否定が揃うと、`Onto::InconsistencyError` の `conflicts` に `:negative_property` と双方の根拠が残ります。

`classify_value` は `has_value` と同じ条件で `:entailed`、`:refuted`、`:unknown` を返します。`negative_evidence` は否定の証拠があれば `Evidence`、なければ `nil` を返します。明示した否定は `snapshot.records[id].negative_assertions` と差分の `added_negatives`、`removed_negatives` で確認できます。

[OWL 2 の RDF 対応表](https://www.w3.org/TR/owl2-mapping-to-rdf/) に従い、明示した否定は `owl:NegativePropertyAssertion` で出力します。個体参照と語彙には `owl:targetIndividual`、リテラルには `owl:targetValue` を使います。

## 購入者の別名と同一性

注文の購入者は最大 1 人です。`property :buyer, multiple: true, functional: true` と宣言し、同じ注文にオンライン ID と店頭 ID があれば、両者は同じ購入者だと推論します。購入者の存在自体は保証しません。

```ruby
require_relative "examples/orders"

world = OrdersDemo.new_world
before = world.reason
before.same_as?(:online, :store)          # => true
before[:order].buyer.map(&:id)           # => [:online, :store]
before[:store].member_badge              # => "会員"
puts before.identity_evidence(:online, :store).to_text

world[:order].buyer = [:online]
after = world.reason
after.same_as?(:online, :store)           # => false
after.different?(:online, :store)         # => false
before.diff(after).removed_identity_pairs # => Set[[:online, :store]]
```

- `functional: true` は全個体に対する上限 1 で、Turtle では `owl:FunctionalProperty` です。型の制約や閉鎖から上限 1 が分かった個体でも同じ推論が働きます。相異性や排他な型と衝突した場合は `Onto::InconsistencyError` になります。
- 同じ個体を指す ID ごとに投影を保ち、型・値・参照を共有します。`multiple: false` は Ruby 側で単一の値を要求します。別名が複数返る場合にも `ArgumentError` になるため、配列で受け取る場合は `multiple: true` を使います。
- 再推論で同一性の根拠が消えれば、共有されていたメソッドも新しい結果から外れます。保存と Turtle 出力には明示した事実だけを使います。推論込みの SPARQL では別名間の `owl:sameAs` も検索できます。
- 上限 2 以上で同一性の候補の組み合わせを網羅する推論には対応していません。`same_as?` と `different?` が両方とも偽なら、同一か別個体かは未確定です。

## 店舗と会員番号で同じ会員を見つける

同じ参照先を持つ個体を `inverse_functional: true` で、特定の概念に属してキーを共有する個体を `has_key` で同一と推論できます。[会員照合の例](../examples/members.rb) では、まず店舗の登録先から二つの店舗 ID が同じ店舗だと分かります。その店舗で会員番号が一致するため、アプリと店頭の ID も同じ会員だと分かります。

```ruby
require_relative "examples/members"

world = MembersDemo.new_world
before = world.reason
before.same_as?(:east, :west)            # => true
before.same_as?(:app, :store)            # => true
before[:store].gold_badge                # => "ゴールド会員"
puts before.identity_evidence(:app, :store).to_text

world[:store].number = "B"
after = world.reason
after.same_as?(:app, :store)             # => false
after.different?(:app, :store)           # => false
after[:store].respond_to?(:gold_badge)   # => false
before[:store].gold_badge                # => "ゴールド会員"
```

| 宣言 | 同一性を推論できる条件 |
| --- | --- |
| `property :registry, inverse_functional: true` | 2 個体が同じ登録先を指す。始点の型は問わない |
| `concept(:Member) { has_key :shop, :number }` | 両者が `Member` に属し、店舗と会員番号の両方に共通の値がある |
| `concept(:Member) { has_key :number; has_key :email }` | 両者が `Member` に属し、会員番号かメールアドレスのどちらかに共通の値がある |

[OWL 2 のキーの意味論](https://www.w3.org/TR/owl2-direct-semantics/#Keys) に従い、多値なら各項目で一つずつ共通の値があれば十分です。たとえば店舗がそれぞれ `[:east, :west]` と `[:west]`、番号が `["A"]` と `["A", "B"]` なら、共通の店舗 `:west` と番号 `"A"` を根拠にできます。閉鎖は不要です。値の欠落や不一致だけでは相異性を導きません。キーの値から対象の型への所属を推論することもありません。

- キー照合の対象は登録済みの個体で、推論した型や値、参照先の別名も使えます。項目には個体参照、リテラル、語彙の語を指定できます。語は同じ語彙内の同じ語で照合します。
- 逆機能性は個体参照専用です。逆関係の上限 1 も証明できます。始点が明示した相異性や排他的な型などから直接別個体と分かる場合、参照先にも 1 段先まで相異性を伝えます。
- Turtle には `owl:InverseFunctionalProperty` と `owl:hasKey` を出力します。推論による同一性は保存せず、明示した相異性と衝突すれば `reason` が `Onto::InconsistencyError` を送出します。

## 同一人物の ID を明示して撤回する

`world.assert_same!(a, b)` で、二つの ID が同じ個体を指すと宣言できます。[会員の例](../examples/accounts.rb)ではオンライン、アプリ、店頭の 3 ID が同一人物を指します。オンライン ID にだけ会員の型を登録すると、店頭で発行したレシートにもポイントが付きます。

```ruby
require_relative "examples/accounts"

world = AccountsDemo::Shop.new_world
world.individual(:online, type: :Member)
world.individual(:app, type: :Customer)
world.individual(:store, type: :Customer)
world.individual(:receipt, type: :Order).buyer = [:store]
world.assert_same!(:online, :app)
world.assert_same!(:app, :store)

before = world.reason
before.same_as?(:online, :store)             # => true
before[:receipt].points                      # => 10
before[:online].purchases.map(&:id)          # => [:receipt]
puts before.identity_evidence(:online, :store).to_text

world.retract_same!(:store, :app)
after = world.reason
after.same_as?(:online, :store)              # => false
after.different?(:online, :store)            # => false
after[:receipt].respond_to?(:points)         # => false
before[:receipt].points                      # => 10
```

宣言の順序は問いません。同じ組を何度登録しても 1 件として扱います。撤回は指定した組の宣言だけを取り消します。他の宣言をたどれる場合や `functional`、`inverse_functional`、`has_key` で同一性が導かれる場合は、撤回後も同一です。`assert_different!` や排他的な型と矛盾する場合は `reason` が `Onto::InconsistencyError` を送出します。

`asserted_identity_pairs` は直接宣言した組を返し、`snapshot.identity_pairs` は推論も含めた異なる ID の組を返します。上の例で `before.facts_to_turtle` に出力する `owl:sameAs` は 2 件です。オンラインと店頭の組は再推論で復元できます。同じ ID 同士の宣言も保存できます。

未登録の ID も宣言に使えます。登録済みの別名があれば、その型や閉鎖を使って判定します。宣言だけでは個体のレコードを作りません。対象は個体 ID で、概念名・プロパティ名・語彙の語を置き換える機能はありません。

## 説明と出力

| 呼び出し | 取得するもの |
| --- | --- |
| `after.classify(:latte, :DairyFree)` | 所属・非所属・未確定の判定 |
| `after.classification(:latte, :DairyFree)` | 判定と根拠を持つ不変の結果 |
| `after.explain_not(:latte, :DairyFree)` | 未成立の条件、または現在の所属理由 |
| `after.to_mermaid(:latte, :DairyFree)` | 親条件・材料・反例を含む判定の図 |
| `Cafe.to_turtle` | スキーマの OWL 定義 |
| `after.closure_to_turtle` | 明示した事実と閉鎖公理の Turtle 断片 |
| `after.to_turtle` | 接頭辞、スキーマ、事実、閉鎖公理を含む Turtle 文書 |

Turtle には推論した型や関係を事実として書き戻しません。閉鎖した値は `owl:oneOf`、空なら `owl:Nothing` を使います。Ruby のメソッドは出力対象外です。Onto の推論は上記の規則による前向き推論に限られ、OWL 2 全体の推論は対象外です。

## Turtle で事実を受け渡す

読み込みを使うアプリケーションでは Gemfile に `gem "rdf-turtle", "~> 3.3"` を追加してください。ソースの開発環境には含まれています。

```ruby
require_relative "examples/catalog"

snapshot = CatalogDemo.new_world.reason
facts = snapshot.facts_to_turtle
restored = CatalogDemo::Catalog.world_from_turtle(facts)
snapshot.diff(restored.reason).empty?   # => true
```

`world_from_turtle` は文字列を受け取り、既存のスキーマで新しい World を作ります。入力は `facts_to_turtle` が生成する明示した型、プロパティ値、相異性、同一性、否定表明、閉鎖公理に対応します。スキーマを含む `to_turtle` 全体や任意の OWL 文書の読み込みには対応していません。未定義の型やプロパティ、明示値と異なる閉鎖一覧は拒否します。

RDF のトリプル集合では配列の順序、重複、未設定と空配列の区別は保存されません。一要素でも必ず配列として復元したいプロパティには `multiple: true` を指定してください。空の閉鎖は復元されます。
