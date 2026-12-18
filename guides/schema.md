# 概念と語彙の定義

## 商品・顧客・注文の定義を再利用する

`Onto.fragment` に定義を分けられます。たとえば商品だけを扱うカタログと、商品を参照する受注システムで商品定義を共用できます。

```ruby
require "onto"

products = Onto.fragment(:products) do
  concept(:Product) { property :price, type: :integer }
  concept(:Coffee) { sub_class_of :Product }
end
orders = Onto.fragment(:orders) do
  import products
  concept(:Order) { property :items, multiple: true }
  concept :CoffeeOrder do
    equivalent_to intersection_of(:Order, some_values_from(:items, is_a: :Coffee))
    def points = 10
  end
end

catalog = Onto.define(prefix: "urn:catalog:", fragments: [products])
shop = Onto.define(prefix: "urn:shop:") { import orders }
w = shop.new_world
w.individual(:cup, type: :Coffee)
w.individual(:sale, type: :Order).items = [:cup]
w.reason[:sale].points  # => 10
```

[店舗の例](../examples/shop.rb) は会員と商品の両方を調べ、特典と受け取り時刻の検査を組み合わせます。複数のファイルに分けるときは通常の Ruby の `require_relative` で定義を読み込み、定数に保存した fragment を渡します。

- 同じ fragment は一つのスキーマで一度だけ評価し、全定義が揃ってから前方参照を解決します。循環、同名の別 fragment、重複する概念、互換性のないプロパティ定義はエラーです。
- 名前空間は合成先で一つです。`prefix`、`title`、`version` は合成先で指定します。別のスキーマでは概念の Module を作り直すため、共通の定義から作った型でも Ruby の Module は別です。
- 取り込む対象は信頼できる Ruby の定義ブロックです。外部の `owl:imports` 文書は取得しません。スキーマ差分と Turtle 出力には合成後の定義を使います。

## 概念に名前と定義を付ける

概念には言語ごとの優先名、別名、説明文を付けられます。スキーマの `version` は利用者が管理するオントロジーの版です。

```ruby
require "onto"

Menu = Onto.define(prefix: "https://example.org/menu#") do
  title "カフェ商品オントロジー"
  version "1.0"

  concept :Drink do
    pref_label "飲み物", lang: :ja
    pref_label "Drink", lang: :en
    alt_label "飲料", lang: :ja
    definition "メニューに掲載する飲み物"
  end
end

Menu.lookup("飲料")                    # => [Menu::Drink]
Menu.lookup("Drink", lang: :en)        # => [Menu::Drink]
Menu::Drink.meta.label(:ja)            # => "飲み物"
Menu::Drink.meta.alt_labels(:ja)       # => ["飲料"]
Menu::Drink.meta.definition            # => "メニューに掲載する飲み物"
```

`lookup` は優先名と別名を完全一致で検索し、該当する概念 Module を定義順に一度ずつ返します。言語を省くと全言語が対象です。見つからない場合は空配列になります。候補を一つ選び、`snapshot.instances_of(candidate.meta.name)` でその概念に属する個体を検索できます。

`meta.label`、`meta.alt_labels`、`meta.definition` で言語を省くと、言語タグのない値を取得します。言語タグは `:ja` や `"en-US"` のように指定し、タグの大文字・小文字は区別しません。優先名と定義はそれぞれ言語ごとに一つ、別名は複数指定できます。同じ概念の同じ言語で優先名と別名を兼ねることはできません。

Turtle では概念の注釈を `skos:prefLabel`、`skos:altLabel`、`skos:definition` で表します。スキーマのタイトルと版は名前空間の IRI に `dcterms:title` と `owl:versionInfo` で付与します。注釈は型の推論条件に含めません。

## 統制語彙・シソーラスと商品メタデータ

[商品カタログの例](../examples/catalog.rb)では、商品に付ける分類語を `vocabulary` にまとめます。語を表す `term` と、個体に型やメソッドを与える `concept` は独立しています。語の上下関係を型の判定に使いたいときは、`has_value` で条件を指定します。

```ruby
vocabulary :MenuTerms do
  title "メニュー用語集"
  term(:Latte) { broader :Coffee }
  term :Coffee, code: "C00" do
    pref_label "コーヒー", lang: :ja
    alt_label "珈琲", lang: :ja
    broader :Beverage
    related :Roasting
  end
  term :Beverage
  term :Roasting
  term :OldCoffee, deprecated: true, replaced_by: :Coffee
end

concept :Product do
  property :category, vocabulary: :MenuTerms, domain: :Product
  property :made_by, domain: :Product, range: :Supplier
end
concept :Supplier

concept :CoffeeProduct do
  sub_class_of :Product
  equivalent_to has_value(:category, :Coffee, include_narrower: true)

  def coffee_label = "コーヒー商品"
end
```

次の例はリポジトリのルートで `ruby -Ilib` を使って実行できます。

```ruby
require_relative "examples/catalog"

catalog = CatalogDemo::Catalog
terms = catalog.vocabulary(:MenuTerms)
coffee = terms.lookup("珈琲", lang: :ja).first
coffee.label(:ja)                            # => "コーヒー"
coffee.related.map(&:name)                   # => [:Roasting]
coffee.narrower.map(&:name)                  # => [:Latte]
terms.by_code("C01").ancestors.map(&:name)   # => [:Coffee, :Beverage]
coffee.exact_matches.first.vocabulary.name   # => :Vendor

world = CatalogDemo.new_world
snapshot = world.reason
snapshot.subjects(:category, :Latte).map(&:id)  # => [:latte]
snapshot.subjects(:category, :Coffee)           # => []
snapshot.subjects(:category, coffee, include_narrower: true).map(&:id) # => [:latte]
snapshot[:latte].coffee_label                   # => "コーヒー商品"
puts snapshot.explain_method(:latte, :coffee_label)
snapshot[:latte].made_by.supplier_label         # => "仕入先 cafe"
snapshot.shortest_path(:latte, :cafe).map(&:predicate) # => [:made_by]
catalog.children_of(:Product)                   # => [:CoffeeProduct, :Drink]
puts catalog.taxonomy_to_mermaid

world[:latte].category = :Roasting
snapshot.diff(world.reason)[:latte].removed_methods # => [:coffee_label]
snapshot[:latte].coffee_label                       # => "コーヒー商品"
```

- 語の名前と文字列の `code` は語彙ごとに一意です。`deprecated: true` は非推奨を示し、過去の値の参照や代入も許可します。語彙の `lookup` は優先名と別名を検索し、スキーマの `lookup` は概念を検索します。
- `broader` と `narrower` は直接の上下関係です。片方を定義すると逆向きにも検索できます。`ancestors` と `descendants` は間接的な関係もたどり、語自身を除きます。`related` は双方向です。Onto では上下関係の循環と、上下関係にある語同士の関連語指定を拒否します。
- 別の語彙との対応は `exact_match :Vendor, :Coffee` と `close_match :Vendor, :MilkCoffee` で宣言します。`exact_matches` は双方向に推移し、`close_matches` は直接の近似対応と完全一致を返します。Turtle に書き出す対応関係は明示したものに限ります。[SKOS のマッピング関係](https://www.w3.org/TR/skos-reference/#mapping)に沿った部分実装です。
- 語彙プロパティには Symbol または同じ語彙の語を代入でき、読み取りは Symbol です。配列には `multiple: true` を指定します。未定義語と別語彙の語は代入時に拒否します。語彙プロパティは個体参照用の閉鎖や関係推論の対象外です。
- `subjects` と `has_value` は既定で完全一致です。語彙プロパティで `include_narrower: true` を指定すると、指定した語とそのすべての下位語が対象になります。関連語や別の語彙との対応はたどりません。説明には実際に一致した語から指定した語までの最短経路を一つ表示します。
- Turtle は語彙を `skos:ConceptScheme`、各語を `skos:Concept` として表し、語彙ごとの IRI で同名の語や個体と区別します。`profile.to_shacl` は全語彙プロパティに `sh:targetSubjectsOf` と `sh:in` を出力します。未入力も検出したい項目には `required` を指定します。

### 型の階層と知識グラフ

`world.individual(:latte)` のように初期型を省略できます。値があると `domain` が参照元、`range` が登録済みの参照先に型を与えます。`has_value` から値が増えると、関係の推論、domain・range、全称制約と概念の定義を再評価します。`domain` と `range` のうち、リテラルと語彙値には `domain` のみ指定できます。`false` は値として扱い、`nil` や空配列から型は導出しません。型の根拠は `evidence` の `:domain`、`:range` で確認できます。

`children_of` は直下の型、`descendants_of` は自分を除いた全子孫を名前順で返します。`taxonomy_to_mermaid` は親から子への継承関係を描きます。

`snapshot.shortest_path(:latte, :cafe, via: [:made_by], inferred: false)` は明示した個体参照を順方向にたどり、最短経路を各辺の `Evidence` の配列で返します。既定では推論した辺も一歩に数え、すべての個体参照が対象です。到達できない場合は `nil`、始点と終点が同じ場合は空配列です。未登録の ID は終点にできます。
