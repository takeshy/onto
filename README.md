# Onto

Onto は、個体のデータから所属する概念を推論し、その概念に定義した Ruby メソッドを使えるようにするライブラリです。カフェの例では、材料がすべて乳製品と排他的だと分かると、ラテに `allergy_badge` が加わります。牛乳に替えて再推論すると、新しいラテからそのメソッドが外れます。

## デモを試す

Ruby 3.2 以上を使います。ソースを展開したディレクトリで実行してください。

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

[保存と再検索の例](examples/archive.rb)は開発用の依存 gem が必要です。`bundle install` の後に `bundle exec ruby -Ilib examples/archive.rb` で実行できます。保存には一時ディレクトリを使います。

[カフェの例](examples/cafe.rb)では、飲み物を先に登録し、あとで登録した原料からオーツミルク、ラテの順に分類します。`--turtle` と `--mermaid` は閉鎖後の状態を使います。`--mermaid` の概念名を省略すると `DairyFree` の図を出力します。`--shacl` はメニュー掲載用の検証規則を出力します。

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

[店舗の例](examples/shop.rb) は会員と商品の両方を調べ、特典と受け取り時刻の検査を組み合わせます。複数のファイルに分けるときは通常の Ruby の `require_relative` で定義を読み込み、定数に保存した fragment を渡します。

- 同じ fragment は一つのスキーマで一度だけ評価し、全定義が揃ってから前方参照を解決します。循環、同名の別 fragment、重複する概念、互換性のないプロパティ定義はエラーです。
- 名前空間は合成先で一つです。`prefix`、`title`、`version` は合成先で指定します。別のスキーマでは概念の Module を作り直すため、共通の定義から作った型でも Ruby の Module は別です。
- 取り込む対象は信頼できる Ruby の定義ブロックです。外部の `owl:imports` 文書は取得しません。スキーマ差分と Turtle 出力には合成後の定義を使います。

## 最小例

```ruby
require "onto"

Cafe = Onto.define(prefix: "https://example.org/cafe#") do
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

world = Cafe.new_world
world.individual(:oats, type: :Plant)
world.individual(:milk, type: :Dairy)
latte = world.individual(:latte, type: :Drink)
latte.ingredients = [:oats]

puts world.reason.explain_not(:latte, :DairyFree)
# 1. :ingredients が未閉鎖です。

latte.close_property!(:ingredients)
before = world.reason
puts before[:latte].is_a?(Cafe::DairyFree)  # true
puts before[:latte].allergy_badge           # 🌿 乳製品不使用

latte.ingredients = [:milk]
after = world.reason
puts after[:latte].respond_to?(:allergy_badge)  # false
puts after.explain_not(:latte, :DairyFree)
# 1. 反例: :milk は :Dairy に属します。

puts before[:latte].ingredients.first.id  # oats
puts after[:latte].ingredients.first.id   # milk
```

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

[商品カタログの例](examples/catalog.rb)では、商品に付ける分類語を `vocabulary` にまとめます。語を表す `term` と、個体に型やメソッドを与える `concept` は独立しています。語の上下関係を型の判定に使いたいときは、`has_value` で条件を指定します。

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

## スナップショットの活用

次の例はリポジトリのルートで `ruby -Ilib` を使い、上から順に実行できます。

### 型と参照から検索する

```ruby
require_relative "examples/cafe"

world = CafeDemo.new_world
draft = world.reason
CafeDemo.close_ingredients(world)
before = world.reason

before.instances_of(:DairyFree).select { |drink| drink.price <= 850 }.map(&:id)
# => [:oat_latte]
before.subjects(:made_from, :oats).map(&:id)
# => [:oat_milk]
before.subjects(:ingredients, before[:oat_milk]).map(&:id)
# => [:oat_latte]
```

`instances_of` は明示・継承・推論による所属を含みます。`subjects` は値を一つ指定し、参照元を個体ごとに一度返します。未登録の参照先は ID で、リテラルは宣言した型の値で検索できます。どちらも同じスナップショット内の個体を登録順に並べた凍結済みの配列を返します。

### 業務上の入力条件を検査する

```ruby
menu = Onto.profile(CafeDemo::CafeOntology) do
  target :Drink do
    required :price
    min_value :price, 0
    required :ingredients
    registered :ingredients
    closed :ingredients
  end
end

report = menu.validate(draft)
report.violations.map { |v| [v.id, v.property, v.rule] }
# => [[:oat_latte, :ingredients, :closed]]
menu.validate(before).valid?  # => true
```

同じスキーマのスナップショットに複数のプロファイルを適用できます。検査対象には継承・推論で所属した個体も含みます。違反の `value` には該当する値、`message` には説明が入ります。

| 規則 | 検査内容 |
| --- | --- |
| `required` | 未設定・`nil`・空配列を検出。`false`、0、空文字列は値として扱う |
| `min_value` | 指定した整数の下限を各値に適用 |
| `registered` | 参照先の ID がすべて登録済みか検査 |
| `closed` | オブジェクトプロパティが閉鎖されているか検査 |
| `current_terms` | 語彙プロパティに非推奨語が含まれていれば、値ごとに報告 |
| `allowed_terms` | 語彙プロパティのすべての値が、指定した語のいずれかに該当するか検査 |

たとえば材料を空にして閉鎖した Drink は、全称条件を満たすため DairyFree と推論されます。同時に掲載用の `required :ingredients` は材料不足を報告します。論理的不整合は `world.reason` の時点で `Onto::InconsistencyError` になります。

### 掲載する商品に使える語を制限する

たとえば飲料の一覧に掲載する商品には、飲料の分類語を必須とし、焙煎などの関連語や非推奨語を検出できます。

```ruby
require_relative "examples/catalog"

listing = Onto.profile(CatalogDemo::Catalog) do
  target :Product do
    required :category
    current_terms :category
    allowed_terms :category, :Beverage, include_narrower: true
  end
end
listing.validate(CatalogDemo.new_world.reason).valid?  # => true
```

`allowed_terms :category, :Coffee, :Latte` のように複数の語を指定できます。既定は完全一致です。`include_narrower: true` を指定すると各語の下位語も許可します。`has_value` は一致する値が一つあれば成立しますが、`allowed_terms` は許可範囲から外れた値をすべて報告します。非推奨語の検査は `current_terms`、未入力の検査は `required` を併用します。

### 非推奨語を置き換えて分類の変化を確認する

`term :OldCoffee, deprecated: true, replaced_by: :Coffee` のように、同じ語彙内の後継語を指定できます。後継語の前方参照は可能です。未定義の後継語、循環、現行語への `replaced_by` の指定はスキーマ定義時に拒否します。

```ruby
require_relative "examples/catalog"

original = CatalogDemo.new_world
original[:latte].category = :OldCoffee
before_terms = original.reason
issue = CatalogDemo::Profile.validate(before_terms).violations.first
issue.message  # => ":category の :OldCoffee は非推奨です。後継語は :Coffee です。"

candidate = original.with_term_replacements
revised = candidate.reason
change = before_terms.diff(revised)[:latte]
change.changed_properties[:category]  # => [:OldCoffee, :Coffee]
change.added_methods                  # => [:coffee_label]
CatalogDemo::Profile.validate(revised).valid?  # => true
original[:latte].category             # => :OldCoffee
candidate[:latte].category            # => :Coffee
```

`with_term_replacements` は World 全体の語彙プロパティに対して、後継語をたどり現行語に置換した編集用のコピーを返します。検証プロファイルの対象外の個体も含みます。現行語までたどれない場合は元の値を残します。配列の順序と重複、同名の個体 ID、文字列、閉鎖状態、相異性と同一性の宣言は保たれます。保存・復元や `reason` だけで置換が起きることはありません。置換後の型が互いに排他的なら、コピーの `reason` が `Onto::InconsistencyError` を送出します。

`term.replaced_by` は直後の語、`term.replacement` は最終的な現行語を返し、該当しなければ `nil` を返します。Turtle では明示した後継語への関係を [`dcterms:isReplacedBy`](https://www.dublincore.org/specifications/dublin-core/dcmi-terms/#isReplacedBy) で出力します。上位語や別語彙の対応から置換先を推測することはありません。

### 値の範囲、件数、条件付き必須を検査する

```ruby
require_relative "examples/shop"

checkout = Onto.profile(ShopDemo::Shop) do
  target :Order do
    min_count :items, 1
    max_count :items, 10
    min_length :code, 2
    max_length :code, 8
    pattern :code, /\A[A-Z][0-9]+\z/i
    required_if :pickup, takeout: true
  end
  target(:Product) { max_value :price, 5000 }
end
checkout.validate(ShopDemo.world.reason).violations.map(&:property) # => [:pickup]
```

上記の規則を Ruby と SHACL で使えます。上下限は境界を含み、値の件数は明示した値の重複を除いて数えます。異なる ID は別の入力値として数えます。OWL の個数制約で必要な相異性の証明は行いません。`required_if` は条件に指定した値が明示値のどれかに一致するとき、対象の入力を要求します。`false` も値として扱います。

正規表現は文字列か Regexp を指定できます。外部検証と共用するときは両処理系で意味が一致する構文を使ってください。SHACL 出力では先頭の `\A` と末尾の `\z` を `^` と `$` に変換し、フラグは `i` に対応します。複数行の境界や Ruby 独自の構文は互換性を保証しません。

### SHACL で外部検証する

プロファイルから検証用の Turtle を生成できます。検証対象のデータには `before.to_turtle` を使い、SHACL の文書と分けて検証器に渡します。

```ruby
menu.to_shacl                    # クラスごとに適用する規則
menu.to_shacl(snapshot: before)  # before で対象になった個体に適用する規則
```

通常は `sh:targetClass` を出力します。たとえば `target :Blend` は、外部検証器が推論を行わない場合、明示した事実だけからはオーツラテを検査対象にできません。`snapshot:` を指定すると、Onto が推論した所属も含め、その時点の対象を `sh:targetNode` で列挙します。対象が変わるたびに再生成してください。

`required` は `sh:minCount 1`、`min_value` は `sh:minInclusive` に対応します。`registered` と `closed` は Onto の Turtle 表現を前提にします。前者は参照先の `owl:NamedIndividual` への所属、後者は指定プロパティに対する `owl:oneOf` または `owl:Nothing` を含む閉鎖公理の存在を検査します。SHACL の `sh:closed` は許可されるプロパティを限定する別の規則です。

`current_terms` と `allowed_terms` は、対象の型または個体に限って適用する `sh:in` を追加します。語彙全体の登録語を検査する既存の `sh:targetSubjectsOf` はそのまま出力します。

外部検証にはスキーマを含む `snapshot.to_turtle` と `profile.to_shacl`、または事実だけの `snapshot.facts_to_turtle` と `profile.to_shacl(snapshot: snapshot)` を組み合わせます。事実だけでは継承関係がなく、親クラスを対象にした規則が適用されないことがあります。Onto 独自の推論で対象が決まるときも後者を使ってください。

### 所属・非所属・未確定を区別する

`snapshot.classify(id, concept)` は次のいずれかを返します。第 1 引数には個体の ID または個体を渡せます。

| 判定 | 意味 | `instance_of?` | `disjoint_from?` |
| --- | --- | --- | --- |
| `:entailed` | 所属を証明できた | true | false |
| `:refuted` | 非所属を証明できた | false | true |
| `:unknown` | どちらの証拠も足りない | false | false |

[注文を確認する例](examples/review.rb) では、注文に `DairyFree` に属さない商品が少なくとも一つあると `NeedsReview` を導きます。

```ruby
concept :NeedsReview do
  sub_class_of :Order
  equivalent_to some_values_from(:items, is_a: complement_of(:DairyFree))

  def review_notice = "注文内容を要確認"
end
```

オーツ麦だけが登録されていても、材料の列挙が未閉鎖ならラテの判定は未確定です。一方、牛乳が一つでもあれば、未閉鎖でも `DairyFree` の必要条件に反します。非所属の証拠を注文の分類にも使えます。

```ruby
require_relative "examples/review"

world = ReviewDemo.new_world
p world.reason.classify(:latte, :DairyFree)          # :unknown

world[:latte].ingredients = [:milk]
before = world.reason
result = before.classification(:latte, :DairyFree)
p result.status                                      # :refuted
puts result.evidence.to_text                         # 牛乳が反例
puts before[:order].review_notice                    # 注文内容を要確認

world[:latte].ingredients = [:oats]
world[:latte].close_property!(:ingredients)
p world.reason.classify(:latte, :DairyFree)          # :entailed
p world.reason.classify(:order, :NeedsReview)        # :unknown
world[:order].close_property!(:items)
after = world.reason
p after.classify(:order, :NeedsReview)               # :refuted
p after[:order].respond_to?(:review_notice)          # false
puts before[:order].review_notice                    # 変更前の結果はそのまま
```

- `classification` は判定と根拠をまとめて返します。`result.evidence.to_mermaid` で前提を図にできます。判定だけが必要な場合は `classify` を使います。
- 排他関係、親概念への非所属、`equivalent_to` や `sub_class_of` が課す必要条件への反例を使います。例えば閉鎖済みの一覧が空なら、その一覧に値を要求する存在制約に反します。単に値が未入力だったり、別個体であることが分からなかったりする場合は非所属を導きません。
- 注文の例で `NeedsReview` が意味するのは、`DairyFree` への非所属を証明できる商品があることです。未確定のまま掲載したくない場合は `classify` の結果を確認するか、検証プロファイルを使います。
- `DairyFree` と明示したラテに牛乳が入っていれば、`world.reason` が `Onto::InconsistencyError` を送出します。不整合なスナップショットは返しません。`:unknown` は Onto の対応範囲で証明が得られないことを示します。

### 不整合の原因をたどる

`Onto::InconsistencyError#conflicts` で、不動点で検出した矛盾を個別に調べられます。[不整合の例](examples/conflicts.rb) では、乳製品不使用と明示したラテの材料を牛乳に変更します。材料の一覧が未閉鎖でも、牛乳が一つあれば反例になります。

```ruby
require_relative "examples/review"

world = ReviewDemo.new_world
world[:latte].assert_type!(:DairyFree)
world[:latte].ingredients = [:milk]

begin
  world.reason
rescue Onto::InconsistencyError => error
  error.conflicts.map { |c| [c.subject, c.kind] }
  # => [[:latte, :requirement], [:milk, :exclusion]]
  conflict = error.conflicts.find { |c| c.subject == :latte }
  rule, counterexample = conflict.evidence.premises
  rule.predicate              # => :equivalent_to
  rule.object                 # => [:all_values_from_not, :ingredients, :Dairy]
  counterexample.kind         # => :impossible_all
  puts conflict.to_text
  puts conflict.to_mermaid
end

world[:latte].retract_type!(:DairyFree)
world.reason.classify(:latte, :DairyFree)  # => :refuted
```

この例では同じ入力から二つの矛盾が見えます。ラテの側では、明示した型の必要条件と材料の事実が衝突します。牛乳の側では、ラテの全称制約から導いた `:Dairy` への非所属が明示した所属と衝突します。修正するときは、型の明示と材料のどちらが誤っているかを確認します。

| `conflict.kind` | 根拠から確認できること |
| --- | --- |
| `:requirement` | 所属や参照元から課された条件と、その反例 |
| `:exclusion` | 同じ型への所属と非所属 |
| `:disjoint` | 排他宣言と両方の型への所属 |
| `:identity` | 同一性と、明示または個数制約から得た相異性 |
| `:closure` | 閉鎖した一覧、推論された参照、各候補との相異性 |

`error.message` は検出した矛盾をまとめて説明します。`conflict.message` はそのうちの一件で、`conflict.to_h` には根拠も含まれます。根拠は不変で、World を編集しても変化しません。検出件数は修正箇所の数とは限りません。すべての証明経路の列挙や、矛盾を起こす最小の公理集合の計算は行いません。

### 型とメソッドの根拠をたどる

```ruby
puts before.explain(:oat_latte, :DairyFree)
puts before.explain_method(:oat_latte, :allergy_badge)
proof = before.evidence(:oat_latte, :DairyFree)
proof.kind             # => :inferred
proof.to_h[:premises].map { |p| p[:kind] }
# => [:asserted, :all_values_from_not]
puts proof.to_mermaid
```

型の根拠は `:asserted`（明示）、`:inherited`（継承）、`:inferred`（推論）、`:refuted`（非所属）、`:unproven`（未確定）などで区別します。導出に複数の経路がある場合は、最初にその型を得た根拠を記録します。`proof.to_text` と `proof.to_mermaid` は前提を再帰的に表示し、共通部分を一度だけ展開します。`explain_method` は実際に選ばれた公開メソッドの提供元から根拠をたどります。概念が提供する公開メソッドが見つからない場合は `ArgumentError` になります。

### 材料の確認を撤回したときの判定と出典

[出典の例](examples/provenance.rb) は `ruby -Ilib examples/provenance.rb` で実行できます。原材料メーカーから「乳製品ではない」と確認できたことを明示し、レシピ台帳を材料一覧と閉鎖の出典にします。

```ruby
require_relative "examples/cafe"

w = CafeDemo::CafeOntology.new_world
w.source(:supplier, name: "原材料メーカー", url: "https://example.org/ingredients")
w.source(:menu, name: "レシピ台帳")
w.individual(:milk, type: :Ingredient)
w.assert_not_type!(:milk, :Dairy, source: :supplier)
w.individual(:latte, type: :Drink) do |d|
  d.set!(:ingredients, [:milk], source: :menu)
  d.close_property!(:ingredients, source: :menu)
end

before = w.reason
before.method_evidence(:latte, :allergy_badge).sources  # => [:menu, :supplier]
before.sources[:supplier][:name]                       # => "原材料メーカー"
trial = before.what_if { |copy| copy.retract_not_type!(:milk, :Dairy) }
trial.diff[:milk].changed_classifications[:Dairy]      # => [:refuted, :unknown]
trial.diff[:latte].changed_classifications[:DairyFree] # => [:entailed, :unknown]
trial.diff[:latte].removed_methods                     # => [:allergy_badge]
```

`changed_classifications` は両側に存在する個体と概念について、三値の変化を返します。たとえば材料が乳製品だと判明すると、ラテに付く型が変わらなくても `DairyFree` が `:unknown` から `:refuted` へ変わります。`newly_refuted_types` にその概念が入り、ラテも `changed_ids` に含まれます。逆の変化は `no_longer_refuted_types` で確認できます。

`assert_not_type!` の明示は下位概念と同一個体の別名にも伝わります。親への非所属は自動的には導きません。所属と衝突すれば推論の不動点で不整合になります。`record.negative_types`、差分の `added_negative_types` と `removed_negative_types`、保存データには明示分だけが残ります。Turtle の事実には `owl:complementOf` への所属として出力し、同じ形式を読み込めます。

出典 ID は一つの Symbol または配列で渡せます。`record.assert_type!(:PlantBased, source: :supplier)`、`assert_not_type!`、`assert_not!`、`close_property!` に同じ事実の出典を追加できます。`set!` は値の一覧とその出典をまとめて置換します。通常の代入はそのプロパティ値の出典を外し、値が変わると閉鎖の出典も外します。出典 ID の重複登録と未登録 ID の指定はエラーです。

`Evidence#sources` は採用した証明に現れる出典 ID を重複なく返します。出典の登録情報の変化は `diff.changed_sources`、各事実の出典の変化は `diff[id].changed_fact_sources` で確認できます。同一性・相異性の宣言とスキーマの公理への出典付与は対象外です。出典は JSON で保存し、Turtle には含めません。

### 同じ結論を別の根拠で支えられるか

[出典の監査と編集の例](examples/audit.rb) は `ruby -Ilib examples/audit.rb` で実行できます。

```ruby
require_relative "examples/provenance"

w = ProvenanceDemo.new_world
w.source(:farm, name: "Farm")
w[:milk].assert_type!(:PlantBased, source: :farm)
s = w.reason
s.proofs(:latte, :DairyFree).map(&:sources).sort
# => [[:farm, :menu], [:menu, :supplier]]
s.essential_sources(:latte, :DairyFree) # => [:menu]
impact = s.without_source(:farm)
impact.diff[:latte].changed_evidence       # => [:DairyFree]
impact.diff[:latte].changed_method_sources # => {allergy_badge: [[:farm, :menu], [:menu, :supplier]]}
impact.snapshot[:latte].allergy_badge
```

所属・非所属の判定が同じまま採用された証明が変わった型も `diff[id].changed_evidence` と `diff.changed_ids` に含みます。出典 ID の変化は型ごとの `changed_type_sources`、引き続き使えるメソッドごとの `changed_method_sources` で確認できます。判定自体の変化は `changed_classifications` で確認します。

`proofs(id, type, limit: 8, max_trials: 64)` は所属・非所属の証明を返す Enumerable です。未確定なら空です。最初の証明から明示した前提を順に外し、同じ結論が得られる経路を幅優先で探します。`trials` は再推論の回数です。`truncated?` は証明数や試行数で探索を打ち切ったことを表します。`complete?` が真でも、同一の前提集合からの別の導出や OWL 全体の証明を網羅する保証はありません。一つの事実に付いた複数の出典は一つの証明にまとまります。

出典撤回では次の操作を使えます。

- `s.facts_from(:farm)` は出典付きの明示事実を `kind`、`id`、`field`、`value` で返します。`s.depends_on(:farm)` は撤回前後で差のある個体 ID を、根拠だけの変化も含めて返します。
- `s.without_source(:farm)` は元の状態を保つ Preview です。`w.retract_source!(:farm)` は出典の登録と引用を削除します。他の出典が残る事実は維持し、最後の出典が外れた事実は撤回します。出典なしで登録後に引用を付けた事実にも同じ規則が適用されます。
- 閉じた一覧から値を撤回すると、その一覧の閉鎖も解除します。最後の材料が消えても空の一覧が完全とは限らないためです。証明探索でも同じ扱いです。
- `s.essential_sources(id, type)` は登録出典を一つずつ独立に撤回し、判定が変わるものを返します。未確定なら空です。複数出典を同時に失う影響は含みません。各試行で全件を再推論し、概念の `extended` フックも動きます。

### 所属できない概念を調べる

```ruby
schema = Onto.define(prefix: "urn:menu:") do
  concept(:Plant) { disjoint_with :Dairy }
  concept(:Dairy)
  concept :Impossible do
    sub_class_of :Plant
    sub_class_of :Dairy
  end
end
schema.unsatisfiable_concepts           # => [:Impossible]
schema.explain_unsatisfiable(:Impossible)
# => ":Impossible に必要な :Dairy と :Plant は排他的です。"
```

個体を作らずに、排他的な祖先や積集合、個数の上下限、機能性、全称制約と存在制約の衝突などを調べられます。所属不能な概念の個体が必須なら参照元にも伝わります。該当する型の個体が存在しない限り、空の概念だけで World が不整合になることはありません。検出するのは必要条件から証明できる一部のケースです。`nil` は矛盾が見つからなかったことを表します。

存在制約と 1 以上の下限では、参照先の条件を入れ子の中まで調べます。たとえば「原料を持つ材料が少なくとも一つ必要」で、指定された原料の概念が空なら、材料を要求した概念も空です。「原料はすべてその概念に属する」だけなら、原料が 0 個でも成立します。

個数や複合式からも、次のような結論を導けます。

- 「材料が 1 個以上」の否定から上限 0 を導きます。材料が 0 個と証明できれば、未閉鎖でも材料に対する全称条件が成立します。「乳製品の材料が 0 個」だけでは、他の材料の有無は未確定です。
- `(A ∧ C) ∨ ¬C` は `A` が分かれば成立します。`C` の判定は未確定のまま、説明に場合分けの根拠を残します。任意の論理式の全組み合わせを探索する機能はありません。
- 「飲み物かつ乳製品を含む」と同値の概念への非所属から、飲み物だと分かっている場合に限り、各材料が乳製品に属さないと推論できます。

### 定義から包含・同値・冗長性を調べる

[分類の例](examples/classification.rb) では、価格が整数なので「500 円未満」と「499 円以下」が同値です。「300 円以上、500 円未満」はどちらにも含まれます。個体を登録する前に調べられます。

```ruby
require_relative "examples/classification"

schema = ClassificationDemo::Menu
t = schema.taxonomy
t.subsumption(:LunchOffer, :Cheap)    # => :entailed
t.subsumption(:Cheap, :LunchOffer)    # => :unknown
t.equivalent_concepts(:Cheap)         # => [:Budget]
t.inferred_parents_of(:LunchOffer)    # => [:Budget, :Cheap]
puts t.explain_subsumption(:LunchOffer, :Cheap)
puts t.explain_equivalence(:Cheap, :Budget)
puts t.explain_unsatisfiable(:Impossible)
t.redundant_axioms.each { |r| p [r.concept, r.kind, r.target] }
# => [:SetLunch, :sub_class_of, :Product]
puts schema.taxonomy_to_mermaid(inferred: true)
puts schema.inferred_axioms_to_turtle
```

- 各問い合わせはスキーマからも呼べます。`schema.taxonomy` はスキーマごとに同じ分類結果を返します。`schema.ancestors_of` と Ruby の継承関係は宣言どおりです。`inferred_parents_of` は同値な概念と、ほかの親を経由する上位概念を除いた、新たな直接の親を返します。
- 親、積集合、プロパティの定義域、数値範囲や個数の包含などから必要条件を展開します。同値定義は親を含む全条件を証明できたときに適用します。`:unknown` は包含を証明できなかったことを表します。OWL 2 全体の決定手続きではありません。
- 空と証明した概念はすべての概念に含まれます。図と推論公理の Turtle には `owl:Nothing` との同値性を示します。通常の `schema.to_turtle` に推論した公理は加えません。
- 冗長性の検査では、`sub_class_of` を一つずつ外しても同じ条件を証明できるかを調べます。空と判明した概念や、同値定義の一部でもある親宣言は対象から除きます。各候補は独立に検査しており、複数の同時削除や Ruby のメソッド継承への影響は保証しません。

### 定義から得た包含・排他性を個体に適用する

スキーマを確定するときに包含・排他関係を計算し、以後の推論で共有します。和集合では残るすべての候補に共通する上位概念を導きます。別々の制約から同じ範囲に対する下限 2 と上限 2 が証明できれば、厳密個数 2 も成立します。複数の存在条件を同じ個体が満たせる場合があります。各条件の対象が互いに排他的だと証明できるときに下限を合算します。

例えば `LunchOffer` が `Cheap` に含まれるとき、ランチ商品が必ずある注文には、具体的な商品 ID が未入力でも割引が付きます。

```ruby
require "onto"

orders = Onto.define(prefix: "urn:orders:") do
  concept(:Cheap) do
    property :price, type: :integer
    equivalent_to data_some_values_from(:price, lt: 500)
  end
  concept(:LunchOffer) { equivalent_to data_some_values_from(:price, gte: 300, lt: 500) }
  concept(:Member)
  concept(:LunchOrder) do
    property :items, multiple: true
    property :buyer, functional: true
    sub_class_of some_values_from(:items, is_a: :LunchOffer)
    sub_class_of some_values_from(:buyer, is_a: :Member)
  end
  concept(:DiscountOrder) do
    equivalent_to some_values_from(:items, is_a: :Cheap)
    def discount = 50
  end
end

world = orders.new_world
world.individual(:aya)
world.individual(:order, type: :LunchOrder).buyer = :aya
result = world.reason
result[:order].discount                  # => 50
result[:order].items                     # => nil
result.classify(:aya, :Member)           # => :entailed
puts result.explain_method(:order, :discount)
```

`buyer` は最大 1 人で会員が必ず存在するため、既知の購入者 `aya` は会員です。未閉鎖でもこの推論は成立します。購入者の上限が不明なら、登録が 1 人だけでも別の会員が購入者である可能性が残ります。最大 1 人の購入者に排他的な 2 種類の型を要求すれば、購入者 ID がなくても不整合です。

個体の事実から直接得た証明を優先し、スキーマから新しい型や非所属を得た場合はその根拠も説明と図に含めます。元の親宣言や明示事実には追加しません。 例えば `DiscountOrder` への非所属が分かれば `LunchOrder` にも属せません。`LunchOrder` への非所属だけでは `DiscountOrder` への非所属は導きません。

### 業務ルールをテストする

`Onto.spec` で期待する三値の判定やメソッドを検査できます。[カフェのテスト例](examples/cafe_spec.rb) は `ruby -Ilib examples/cafe_spec.rb` で実行できます。

```ruby
require_relative "examples/cafe"

Onto.spec(CafeDemo::CafeOntology) do
  scenario "材料の確認待ち" do
    individual(:milk, type: :Ingredient)
    unknown :milk, :Dairy
  end
  scenario "所属と非所属の衝突" do
    individual(:milk, type: :Dairy)
    world.assert_not_type!(:milk, :Dairy)
    inconsistent
  end
end
```

各シナリオの最後に独立した World を一度推論し、`entails`、`refutes`、`unknown`、`responds_to` を検査します。`inconsistent` は単独で使い、推論時の `Onto::InconsistencyError` だけが期待どおりの結果です。成功するとシナリオ数と検査数を返し、期待と異なる場合は `Onto::SpecFailure` を送出します。Minitest や RSpec のテスト内でもそのまま呼び出せます。

### 編集による影響を比較する

```ruby
world[:oat_latte].ingredients = [:espresso, :cow_milk]
after = world.reason
diff = before.diff(after)
diff.changed_ids                         # => [:oat_latte]
diff[:oat_latte].removed_types           # => [:DairyFree]
diff[:oat_latte].removed_methods         # => [:allergy_badge]
diff[:oat_latte].changed_properties[:ingredients]
# => [[:espresso, :oat_milk], [:espresso, :cow_milk]]
puts diff.explain
```

同じスキーマで作成した二つのスナップショットを ID ごとに比較します。`status` は `:added`、`:removed`、`:changed`、`:unchanged` のいずれかです。型は `added_types`、`removed_types`、`retained_types`、概念の公開メソッドは `added_methods`、`removed_methods` で確認できます。同名メソッドの提供元の変更は `changed_method_owners` に `{ label: [:Alpha, :Zeta] }` の形で入ります。

明示した型と閉鎖状態の変更も比較します。個体間の相異性の宣言は `diff.added_different_pairs` と `diff.removed_different_pairs` で確認できます。同一性の宣言は `added_asserted_identity_pairs` と `removed_asserted_identity_pairs`、推論を含む同一性の変化は `added_identity_pairs` と `removed_identity_pairs` で確認できます。宣言だけが変わり個体の事実や型に影響がない場合、`changed_ids` は空でも `diff.empty?` は `false` です。

### 同名メソッドの競合を仮編集で確認する

編集中の World を変更せずに、事実を変えた場合の推論結果を `what_if` で比較できます。[割引の例](examples/offers.rb) では会員割引とクーポンがそれぞれ `offer` を定義しています。注文にクーポンを足すと、両方の型に所属したまま、呼ばれるメソッドの提供元が変わります。

```ruby
require_relative "examples/offers"

world = OffersDemo.new_world
trial = world.what_if { |copy| copy[:order].coupon = "SPRING" }
trial.success?                                      # => true
trial.before[:order].offer                          # => "会員割引"
trial.after[:order].offer                           # => "春のクーポン"
world[:order].coupon                                # => nil
trial.after.method_providers(:order, :offer)        # => [:CouponOffer, :MemberOffer]
trial.after.method_conflicts(:order)                # => { offer: [:CouponOffer, :MemberOffer] }
trial.diff[:order].changed_method_owners[:offer]    # => [:MemberOffer, :CouponOffer]
puts trial.after.explain_method(:order, :offer)
puts trial.after.method_evidence(:order, :offer).to_mermaid
```

`method_providers(id, name)` はその公開メソッドを提供する概念を Ruby の探索順で返します。先頭が選ばれた概念で、該当する公開メソッドがなければ空配列です。`method_conflicts(id)` は独立した実装が競合するメソッドに絞り、子が上書きした親の実装と、同じプロパティの自動生成リーダー同士を除きます。引数を省略した `method_conflicts` は競合のある個体だけを ID 別に返します。

- 独立した概念では概念名順、複数の親では Ruby の `include` 順に従います。例でクーポンが先に選ばれるのは `CouponOffer` が `MemberOffer` より名前順で先だからです。割引の業務上の優先順位を指定したい場合は両方の概念を継承する子に `offer` を定義し、該当する注文をその子に分類してください。
- 競合があっても通常の推論は成功します。競合を例外として扱う場合は `world.reason(strict_methods: true)` または `snapshot.check_method_conflicts!` を使います。`Onto::MethodConflictError#conflicts` で全件を調べられます。OWL の不整合は `Onto::InconsistencyError` です。
- `changed_method_conflicts` はメソッドごとに競合する概念の変更前後の組を返します。競合のなかった側は `nil` です。選ばれた提供元が変わらず、競合だけが解消した場合も差分に残ります。

### 不整合を解消する撤回案を調べる

```ruby
require_relative "examples/shop"

w = ShopDemo.world
w.assert_not_type!(:aya, :Member)
report = w.repairs(max_changes: 1, limit: 10, max_trials: 100)
report.candidates.map(&:explain)
# => [":aya の :Member への所属を撤回", ":aya の :Member への非所属を撤回"]
candidate = report.candidates.find { |c| c.edits.first.kind == :not_a }
candidate.snapshot[:order].points # => 10
corrected = candidate.to_world
```

所属・非所属、値・値の否定、閉鎖、同一性・相異性の明示を撤回する組を、小さい組から試します。矛盾の根拠にある事実を優先し、コピー上で再推論と投影に成功した案だけを残します。元の World は変更しません。入力値の除去では同じ値をすべて除きます。候補の検査でも概念の `extended` フックが動く点に注意してください。

修正案・出典の撤回・証明探索は `record.retract_value!(:ingredients, :milk)` と同じ規則に従います。存在する材料を撤回すると一覧を開き、残った材料の出典を保持します。最後の牛乳を撤回しただけでは乳製品不使用を証明できません。閉じた一覧に `record.ingredients = []` と代入した場合は、完全な一覧を置き換えたものとして閉鎖を維持します。`candidate.opened_properties` で閉鎖を解除する個体と項目の組を確認できます。

`conflicts` は元の不整合、`trials` は検討した組の数です。すでに成功した案を含む組では推論を省きます。`max_changes` は一案の撤回数、`limit` は候補数、`max_trials` は検討数の上限で、既定値は例のとおりです。候補数・検討数で打ち切ると `truncated?` が真になります。空の候補一覧だけでは、修正不能とは判定できません。

### 検証して編集を確定する

```ruby
require_relative "examples/shop"

w = ShopDemo.world
w[:order].pickup = "12:00"
result = w.transaction(validate: ShopDemo::Checkout, strict_methods: true) do |draft|
  draft[:order].pickup = nil
end
result.committed?                 # => false
result.violations.map(&:property) # => [:pickup]
w[:order].pickup                  # => "12:00"
```

`transaction` ではブロック引数のコピーだけを編集します。推論、投影、任意のメソッド競合検査とプロファイル検証に成功すると、明示した事実を元の World に反映し、`result.snapshot` に推論結果が入ります。成功後は Record を `w[id]` で取り直します。`validate:` には同じスキーマのプロファイルを一つまたは配列で渡します。

失敗時の `snapshot` は nil です。業務上の違反は `violations`、推論や投影のエラーは `error`、矛盾と競合の詳細は `conflicts` と `method_conflicts` で取得できます。編集ブロックの例外は呼び出し元へ伝えます。確定直前に元の World の明示事実が開始時から変わっていれば、変更を上書きせず `result.stale?` が真になります。ブロックが元の World に直接行った変更や外部への書き込みは取り消せません。スレッド間の排他制御は呼び出し側で行ってください。

### 出典の信頼度と業務への影響で修正候補を並べる

```ruby
w.source(:registry, name: "Registry")
w.source(:staff, name: "Staff")
w[:aya].assert_type!(:Member, source: :registry)
before = w.reason
w.assert_not_type!(:aya, :Member, source: :staff)
report = w.repairs(protect_sources: [:registry], prefer_retracting: [:staff],
                   baseline: before, validate: ShopDemo::Checkout)
report.candidates.first.sources      # => [:staff]
report.candidates.first.lost_methods # => {}
```

`protect_sources:` は指定した出典の事実を撤回対象から除きます。共同出典と、値の変更に伴って失われる閉鎖の出典も保護します。`source_weights: { registry: 10, staff: 1 }` のように非負整数の重みを指定でき、未指定は 0 です。

順位付けを指定した場合、試行範囲内の成功案を、業務違反数、編集数、出典ごとの重みの合計、`prefer_retracting:` に該当する出典数（多い順）、失うメソッド数、失う型数、影響する個体数の順に比較し、最後に `limit` を適用します。同点なら探索順です。`candidate.rank` はこの比較に使う配列です。`require_valid: false` を指定すると、業務違反のある案も `violations` 付きで比較できます。試行上限までに見つかった案の順位です。

`baseline:` には同じスキーマの正常時の Snapshot を渡します。`affected_ids`、`lost_types`、`lost_methods`、`added_types`、`added_methods` はその時点からの差です。省略時の `affected_ids` は直接編集する ID のみで、型とメソッドの増減は nil です。

### 選んだ修正案を元の World に適用する

上の例で選んだ候補を `report.apply_to` で適用できます。[監査の実行例](examples/audit.rb) では、会員登録を保護し、誤って入力した非会員の宣言を撤回してポイントを復元します。

```ruby
choice = report.candidates.first
result = report.apply_to(w, choice, strict_methods: true)
result.committed?                # => true
result.snapshot[:order].points   # => 10
w.reason[:order].points          # => 10

# 適用済みの候補をもう一度使うと、探索時との違いを検出する
retry_result = report.apply_to(w, choice)
retry_result.stale?              # => true
retry_result.committed?          # => false
```

- 同じ `report.candidates` の要素を一つ渡します。別の探索結果の候補や異なるスキーマの World を渡すと `ArgumentError` になります。
- 探索時の入力と適用先を `world.same_facts?(other)` で照合します。不整合な World 同士でも比較でき、個体の登録順、明示型の順序、値の並びと重複、閉鎖、否定、同一性、相異性、出典の登録と引用を確認します。無関係な価格変更でも適用を止めます。`result.stale?` が真なら `error` は `Onto::StaleWorldError` です。最新の World で候補を再探索するか、次の `recheck` を使います。
- 候補の撤回操作をまとめて編集用コピーに適用し、再推論してから確定します。探索時の `validate:` は適用時にも有効です。`apply_to` の `validate:` でプロファイルを追加できます。検証や `strict_methods: true` の検査に失敗すると、`transaction` と同じく変更を反映せず `violations` や `method_conflicts` を返します。

### 編集が入った後に同じ修正案を再確認する

`report.recheck(world, candidate)` で、以前選んだ修正案が最新のデータでも使えるかを調べられます。[監査の例](examples/audit.rb) では、会員情報の修正案を検討中にコーヒーの価格が変わります。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
shop[:order].pickup = "12:00"
shop.source(:registry, name: "Registry")
shop[:aya].assert_type!(:Member, source: :registry)
shop.assert_not_type!(:aya, :Member)
report = shop.repairs(protect_sources: [:registry], validate: ShopDemo::Checkout)
choice = report.candidates.first

shop[:coffee].price = 650
rejected = report.apply_to(shop, choice)
rejected.stale?                      # => true
rejected.input_diff[:coffee].changed_properties # => {price: [500, 650]}
check = report.recheck(shop, choice)
check.status                         # => :matched
check.diff[:coffee].changed_properties # => {price: [500, 650]}
puts check.explain

if check.matched? && check.candidate.violations.empty?
  result = check.apply_to(shop, strict_methods: true)
  result.committed?                  # => true
  shop.reason[:order].points         # => 10
  shop[:coffee].price                # => 650
end
```

再確認は元の探索条件で `world.repairs` または `world.repairs_for` を再実行します。保護条件、出典の優先順位と重み、基準の Snapshot、契約、検証プロファイル、`require_valid:`、探索範囲と上限を引き継ぎます。順位や列挙順が変わっても、追加・撤回する事実がすべて一致する案を探します。再確認だけでは World を編集しません。

| `check.status` | 意味 |
| --- | --- |
| `:matched` | 同じ編集の組が見つかった。`require_valid: false` のときは `check.candidate.violations` で業務違反も確認できる |
| `:resolved` | 最新の World が探索条件を満たしている |
| `:not_found` | 指定した範囲で探索を終え、同じ案がなかった |
| `:truncated` | 候補数または試行数の上限に達し、同じ案を確認できなかった |
| `:missing_sources` | 探索条件で指定した出典が未登録。対象は `check.missing_sources` に入り、再探索は行わない |

`check.previous` は以前の候補、`check.report` は新しい探索結果です。未登録の出典で探索を中止した場合は `report` が nil になります。`matched?` が真のときだけ新しい `candidate` と、以前と今回の修正後の Snapshot を比べた `diff` が得られます。撤回した事実の出典の変化は `check.explain` でも確認できます。

`check.apply_to(shop)` は一致した候補だけに使えます。不一致の場合は `ArgumentError` になり、別の候補に自動で切り替わることはありません。適用時は業務ルールを再検証し、再確認後に編集が入れば `result.stale?` が真になります。追加の `validate:` や `strict_methods:` は適用のたびに指定してください。

### 修正後も必要な型・メソッド・事実を指定する

注文の型を撤回すると、注文に対する受取時刻の検査も対象外になります。`protect_types:` でそのような案を除外できます。型とメソッドは再推論後に検査するため、別の根拠から得られるものも保護できます。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
shop.assert_not_type!(:order, :Order)
report = shop.repairs(protect_types: { order: [:Order] },
                      protect_methods: { order: [:points] },
                      protect_facts: [[:type, :aya, :Member]])
p report.candidates.map { |c| c.edits.first.kind } # => [:not_a]
```

`protect_facts:` は明示した事実を残します。所属・非所属は `[:type, id, type]` と `[:not_a, id, type]`、値と否定は `[:value, id, prop, value]` と `[:negative, id, prop, value]`、閉鎖は `[:closed, id, prop]`、同一性と相異性は `[:same, id, other]` と `[:different, id, other]` です。`snapshot.facts_from(:supplier)` も渡せます。指定した事実が存在しないときは候補がありません。閉鎖を保護すると、閉鎖を解除する値の撤回も除外します。

### 推論結果を契約として検査する

`Onto.spec` と共通の判定で `entails`、`refutes`、`unknown`、`responds_to` を指定できます。未登録の個体は `unknown` の期待にも違反します。メソッドは呼び出さず、応答できるかを検査します。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
reward = Onto.contract(shop.schema) do
  entails :order, :Order
  entails :aya, :Member
  responds_to :order, :points
end
p reward.validate(shop.reason).valid? # => true
result = shop.transaction(ensure_contract: reward) { |draft| draft[:aya].retract_type!(:Member) }
p result.committed? # => false
p result.violations.map(&:rule) # => [:entails, :responds_to]
```

`ensure_contract:` は契約を一つ、または配列で受け取ります。修正探索では契約違反のある案を除外し、既定では `validate:` で指定した業務検証にも通った案だけを返します。保護条件と契約は再確認に引き継ぎます。適用時にはプロファイルと契約の両方を満たす必要があります。

### メソッド提供元、値、個体群を検査する

`responds_to` の `provided_by:` で、Ruby が実際に選ぶ実装の提供元を指定できます。親の実装を継承しただけなら提供元は親です。上書きで提供元が変わると、競合がなくても検査に失敗します。戻り値は検査しません。

`entails_value`、`refutes_value`、`unknown_value` で値や関係を検査できます。判定は `snapshot.classify_value` と共通です。逆関係や推移関係、プロパティ連鎖などで推論した値も対象です。未登録の主語は `:missing` で、未確定という期待にも違反します。

`each_instance_of` で、推論後に指定した型を持つ全個体に同じ検査を適用できます。ブロック内では先頭の個体 ID を省きます。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
before = shop.reason
reward = Onto.contract(shop.schema) do
  each_instance_of :Reward, baseline: before do
    entails :Order
    responds_to :points, provided_by: :Reward
  end
  entails_value :order, :buyer, :aya
  unknown_value :order, :items, :milk
end
result = shop.transaction(ensure_contract: reward) { |d| d[:aya].retract_type!(:Member) }
p result.committed?                        # => false
p result.violations.map(&:property)        # => [:Reward, :points]
```

- `baseline:` なしでは検査時点の対象だけを調べ、対象が 0 件ならグループの違反も 0 件です。
- 同じスキーマの Snapshot を `baseline:` に渡すと、以前の対象がその型を維持していることも検査します。以前の対象にも新規の対象にもブロック内の検査を適用します。
- これらの検査は `Onto.spec` でも使えます。グループの定義ブロックは定義時に一度実行し、シナリオの検査数は個体ごとに展開した件数です。

### 契約を満たす修正候補を探す

`world.repairs_for` は、論理的な矛盾がなくても契約を満たせないときに修正案を探します。次の例では、会員情報が入力されていない状態から、会員であると確認できた場合の変更を試します。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
shop[:aya].retract_type!(:Member)
reward = Onto.contract(shop.schema) { responds_to :order, :points, provided_by: :Reward }
report = shop.repairs_for(reward, add: [[:type, :aya, :Member]], retract: [],
                          baseline: shop.reason)
p report.violations.map(&:rule)                # => [:responds_to]
candidate = report.candidates.fetch(0)
puts candidate.explain
p candidate.added_methods[:order]              # => [:points]
p shop.reason[:order].respond_to?(:points)     # => false

# 会員であることを確認した後に実行する
result = report.apply_to(shop, candidate)
p result.snapshot[:order].points if result.committed?  # => 10
```

- `add:` は既定で空です。登録済みの主語に対する `[:type, :aya, :Member]` と `[:value, :order, :items, :coffee]` の形式で、追加してよい事実を列挙します。新しい個体は作りません。仮説の正しさは適用前に確認してください。
- `retract:` を省略すると、通常の `repairs` と同様に保護されていない明示事実を撤回候補にします。`protect_facts:` と同じ形式で範囲を絞れます。`retract: []` は撤回を禁止します。
- 単一値の置換には旧値の撤回、閉じた一覧への追加には閉鎖の解除が必要です。これらの撤回も編集数に含めます。開いた配列へは既存の値とその出典を残して追加します。
- `max_changes: 1`、`max_trials: 100`、`limit: 10` が既定です。小さい組から試し、成功した案の上位集合は省きます。候補が空でも修正不能とは限りません。探索範囲と `truncated?` を確認してください。
- `report.violations` で元の入力の契約違反と業務違反を確認できます。不整合で推論できなければ `conflicts` を返し、修正後に契約を検査します。`resolved?` は元の入力が整合し目標を満たしているかを示します。`candidate.violations` は業務プロファイルの違反です。再確認・適用には `recheck` と `apply_to` を使います。
- [契約、マージ、修正を組み合わせた例](examples/guarantees.rb) は `ruby -Ilib examples/guarantees.rb` で実行できます。

### 業務検証まで満たす修正と確認元の記録

会員情報と受取時刻の両方が欠けた注文を考えます。会員情報だけでポイントは回復しますが、持ち帰り注文に必要な受取時刻はまだありません。既定の探索では、会員情報を補う案に業務違反が残っていれば、受取時刻も一緒に補う案を試します。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
shop.source(:members, name: "会員台帳")
shop.source(:counter, name: "受付票")
shop[:aya].retract_type!(:Member)
reward = Onto.contract(shop.schema) { responds_to :order, :points, provided_by: :Reward }
member = [:type, :aya, :Member]
pickup = [:value, :order, :pickup, "12:30"]
options = { add: [member, pickup], retract: [], validate: ShopDemo::Checkout }

puts shop.repairs_for(reward, **options, max_changes: 1).explain_failure
report = shop.repairs_for(reward, **options, max_changes: 2)
candidate = report.candidates.fetch(0)
puts candidate.explain

# それぞれの事実を確認してから適用する
confirmed = { member => :members, pickup => :counter }
result = report.apply_to(shop, candidate, confirmed_by: confirmed)
p result.snapshot.method_evidence(:order, :points).sources if result.committed? # => [:members]
```

- `world.repairs` と `world.repairs_for` の既定は `require_valid: true` です。業務違反だけでも探索し、契約、保護条件、指定した検証プロファイルをすべて満たす案だけを返します。条件付き検査の前提も維持するには `protect_facts:` で保護するか、例のように撤回を制限してください。
- 業務違反が残る案も比較したい場合は `require_valid: false` を指定します。業務違反は順位付けに使い、探索の開始条件や成功条件には含めません。適用時には必ず業務検証を行います。
- `confirmed_by:` に登録済みの出典 ID、共同出典の配列、または追加する全事実をキーとする Hash を指定できます。キーは `candidate.edits.grep(Onto::Repairs::Addition).map(&:fact)` で確認できます。撤回事実には付けません。再確認後の `check.apply_to` でも使えます。
- 出典は探索前に World へ登録してください。入力変更後は `recheck` が必要です。未登録の出典、確認対象の過不足、撤回のみの案への指定は `ArgumentError` となり、変更は反映されません。省略すれば追加事実は出典なしです。確認そのものは利用側が行います。

### 探索を終えた理由と試行回数

`report.explain_failure` は候補がないときに、元の違反や不整合、使用できないメソッドを定義した概念の未成立理由、除外・失敗の具体例を返します。すでに解決済みの場合と候補がある場合は nil です。`report.diagnostics` には次の情報があります。

| 項目 | 意味 |
| --- | --- |
| `stop_reason` | 解決済み `:resolved`、編集なし `:no_edits`、指定範囲を探索済み `:exhausted`、試行上限 `:max_trials`、候補数上限 `:limit` |
| `eligible_count`、`excluded` | 試せる編集数、保護・許可範囲などによる除外件数 |
| `rejected`、`examples` | 失敗・省略した組の理由別件数と、理由ごとの最初の具体例 |
| `inference_counts` | 試行中に正常に返った Snapshot の全件推論と差分推論の回数。初回の推論や投影失敗は含みません |

違反した項目や証明、対象個体と参照関係を使って試行順を決めます。単独で成功した編集は以後の組から除きます。入力が整合し、変更の影響を分離できる場合は差分推論を再利用します。試行上限に達したときは、探索順によって見つかる案が変わることがあります。探索完了は指定した編集・件数の範囲に限ります。

[一連の実行例](examples/recovery.rb) は `ruby -Ilib examples/recovery.rb`、無関係な候補を先に並べた比較は `ruby -Ilib benchmark/repairs.rb` で試せます。

### 矛盾がある World の入力差分を調べる

`before.fact_diff(after)` は同じスキーマの二つの World が持つ明示事実を比較します。推論も Ruby 個体の投影も行わないため、どちらか一方、または両方に矛盾がある場合も使えます。

```ruby
require_relative "examples/shop"

shop = ShopDemo.world
shop.assert_not_type!(:aya, :Member)
report = shop.repairs
choice = report.candidates.find { |c| c.edits.first.kind == :not_a }
before = shop.dup

shop.retract_not_type!(:aya, :Member)
input = before.fact_diff(shop)
input.changed_ids                     # => [:aya]
input[:aya].removed_negative_types    # => [:Member]

check = report.recheck(shop, choice)
check.status                          # => :resolved
check.input_diff[:aya].removed_negative_types # => [:Member]
check.diff                            # => nil
puts check.explain
```

`check.input_diff` は探索時から再確認時までの入力差分で、どのステータスでも取得できます。`check.diff` は同じ候補が見つかったときの修正後の Snapshot 同士の差分です。たとえば撤回する事実に出典が追加された場合、修正後にはその事実が消えます。追加の記録は `check.input_diff[id].changed_fact_sources` に残ります。

候補の適用や `transaction` が入力の変更で止まった場合、`result.input_diff` と `result.error.input_diff` に同じ差分が入ります。トランザクションでは開始時と確定直前の元の World を比較し、破棄した編集用コピーの変更は含めません。`stale?` が偽のとき `result.input_diff` は nil です。

- `input.changed_ids` は追加・削除・変更された個体の ID です。`input[id]` の `status`、`added_assertions`、`removed_assertions`、`changed_properties`、`opened_properties` などで内容を確認できます。値の変更は変更前と変更後の組で、未設定は `Onto::FactDiff::UNSET`、明示した nil は nil です。
- 登録済み個体の相対的な順序が変わったときは `input.registration_order`、明示型の相対的な順序が変わったときは `input[id].assertion_order` に前後の配列が入ります。
- 出典登録の変更は `source_changes`、同一性は `added_asserted_identity_pairs` と `removed_asserted_identity_pairs`、相異性は `added_different_pairs` と `removed_different_pairs` に入ります。これらや個体の登録順だけの変更では `changed_ids` が空になるため、差分全体の有無には `input.empty?` を使います。

### 入力差分を適用し、取り消す

`changes.apply_to(world)` で変更を確定し、`changes.reverse.apply_to(world)` で取り消せます。[監査の例](examples/audit.rb) では、会員情報の修正後にコーヒーの価格だけを変更し、元の価格に戻します。

```ruby
require_relative "examples/cafe"

world = CafeDemo.new_world
CafeDemo.close_ingredients(world)
proposed = world.dup
proposed[:oat_latte].ingredients = [:espresso, :cow_milk]
changes = world.fact_diff(proposed)
puts changes.explain

updated = changes.apply_to(world, validate: CafeDemo::MenuProfile, strict_methods: true)
updated.committed? # => true
updated.snapshot[:oat_latte].respond_to?(:allergy_badge) # => false

undo = changes.reverse
restored = undo.apply_to(world, validate: CafeDemo::MenuProfile, strict_methods: true)
restored.committed? # => true
restored.snapshot[:oat_latte].respond_to?(:allergy_badge) # => true
updated.snapshot[:oat_latte].respond_to?(:allergy_badge)  # => false
```

- 適用先は同じスキーマで、差分の変更前と `same_facts?` が成立する World に限ります。別の個体の変更も競合として扱います。`result.stale?` が真なら適用を止め、`result.input_diff` に想定した入力から実際の入力への差分を返します。
- 取り消しも通常の適用と同じ検査を通ります。変更前に矛盾があっても、矛盾を解消する差分は適用できます。その矛盾を復活させる取り消しは拒否されます。`validate:` と `strict_methods:` は適用ごとに指定します。
- `world.transaction(changes: changes, validate: profile)` でも適用できます。編集ブロックとの併用はできません。戻り値は `Onto::TransactionResult` です。成功後は `world[id]` で編集用 Record を取り直してください。
- 差分は比較時点の両方の World の明示事実を凍結して保持します。個体の追加・削除、順序、未設定と nil、出典や閉鎖状態も復元します。推論結果は毎回計算します。差分を保持するメモリは全個体数に応じて増えるため、履歴を残す場合は保持する件数を決めてください。`apply_to` は基準との一致を検査します。分岐した編集には `base.merge(local, remote)` を使えます。

### 入力差分を JSON に保存して後から適用する

`changes.save(path)` で変更案を保存し、`schema.load_fact_diff(path)` で不変の `Onto::FactDiff` を復元できます。たとえば次のように、価格変更を保存した後に読み直して適用し、元の価格に戻せます。

```ruby
require "tmpdir"
require_relative "examples/shop"

shop = ShopDemo.world
shop[:order].pickup = "12:00"
proposal = shop.dup
proposal[:coffee].price = 650

Dir.mktmpdir do |dir|
  path = File.join(dir, "price-change.json")
  shop.fact_diff(proposal).save(path)
  changes = ShopDemo::Shop.load_fact_diff(path)
  puts changes.explain

  result = changes.apply_to(shop, validate: ShopDemo::Checkout)
  if result.committed?
    puts shop[:coffee].price # => 650
    undo = changes.reverse.apply_to(shop, validate: ShopDemo::Checkout)
    puts shop[:coffee].price if undo.committed? # => 500
  elsif result.stale?
    puts result.input_diff.explain
  end
end
```

- 既定の JSON 形式は `onto/fact-diff/1` です。`before` と `after` にそれぞれの時点の全個体の明示事実と出典を収録します。変更のない個体も両方に含むため、ファイルのサイズと共有する情報の範囲に注意してください。
- 各時点に必要な `onto/world/1`〜`onto/world/5` の形式を個別に選びます。読み込み時に両方の `prefix`、`version`、`schema_fingerprint`、各項目を検査します。World 単体のファイルには `schema.load_world(path)` を使います。
- 読み込みだけでは推論も編集も行いません。不整合を解消する変更案も保存できます。推論結果、Ruby のメソッド、検証プロファイルは保存しません。後で適用する際も同じスキーマを用意し、必要な `validate:`、`ensure_contract:`、`strict_methods:` を指定してください。互換性のない定義変更時にはスキーマの `version` を更新してください。

### 変更した項目だけを保存する

`changes.save(path, compact: true)` は変更した項目の旧値・新値と変更前後の照合値を `onto/fact-diff/2` に保存します。`schema.load_fact_diff(path, base: local)` には変更前と同じ明示事実を持つ World が必要です。未変更の項目も含めて SHA-256 で照合し、不一致なら `ArgumentError` になります。照合値は署名ではありません。配列は項目ごと保存し、読み込み後の差分は通常どおり前後の全事実を保持します。

### 分岐した二つの編集を統合する

共通の基準 `base` と同じスキーマの `local`、`remote` を三方向で比較できます。比較時にはどの World も変更しません。[注文の修正から軽量差分の適用までの実行例](examples/revision.rb) は `ruby -Ilib examples/revision.rb` で試せます。

```ruby
require_relative "examples/shop"

base = ShopDemo.world
local, remote = base.dup, base.dup
local[:coffee].price = 650
remote[:order].pickup = "13:00"
result = base.merge(local, remote, validate: ShopDemo::Checkout)
if result.success?
  puts result.preview.after[:order].points # => 10
  puts result.changes.explain              # local から増える変更は受取時刻だけ
  applied = result.apply_to(local)
  puts applied.committed?                  # => true
else
  puts result.explain
end
```

- 同一の変更は一度だけ反映し、独立した項目は統合します。同じプロパティへの異なる代入は配列も含めて競合です。片方で列挙を変更し、他方で閉鎖やその出典を変更した場合も自動では選びません。両側で別の個体や型を末尾に追加した場合は local の追加分が先です。
- 構造上の競合があれば `preview` は nil です。`result.conflicts` の各要素は `kind`、`path`、`base`、`local`、`remote`、`message`、`evidence` を持ちます。項目のパスと値は JSON の表現を使い、未設定は `Onto::FactDiff::UNSET` です。
- 統合できた入力は再推論します。`preview` は推論と投影の結果です。local が不整合なら `preview.before` と `preview.diff` は nil です。統合後の矛盾は `:logical`、投影失敗は `:projection`、契約・業務規則の違反は `:validation`、厳格モードのメソッド競合は `:method` として返します。
- 全検査に成功したときだけ `changes` に local から統合結果への入力差分が入ります。`result.apply_to(local)` は `validate:`、`ensure_contract:`、`strict_methods:` を引き継ぎ、比較後に入力が変わっていたら `stale?` で停止します。差分だけを取り出して適用する場合は検査条件を再指定してください。

### 競合する変更を一つずつ選ぶ

`resolve` は元の比較結果や World を変更せず、選択を反映した結果を返します。

```ruby
require_relative "examples/shop"

base = ShopDemo.world
local, remote = base.dup, base.dup
local[:coffee].price = 650
remote[:coffee].price = 700
remote[:order].pickup = "13:00"
result = base.merge(local, remote, validate: ShopDemo::Checkout)
resolved = result.resolve do |conflict|
  :local if conflict.path == %w[value coffee price]
end
p resolved.apply_to(local).committed? if resolved.success? # => true
p [local[:coffee].price, local[:order].pickup]             # => [650, "13:00"]
```

- `conflict.selectable?` が真の競合だけがブロックに渡ります。`:base`、`:local`、`:remote` から選び、nil で保留します。戻り値にもう一度 `resolve` を呼び出せます。個体の競合を解消した後で項目の競合が判明することもあります。
- 値の競合では配列全体、閉鎖、値と閉鎖の出典をまとめて選びます。個体の追加・削除と編集の競合ではレコード全体を選びます。順序の競合では選んだ側の並びを優先し、独立した追加も保持します。
- 入力を統合できた時点で再推論し、比較時の検査条件を適用します。論理矛盾や契約違反は選択で解除できません。比較後に local が変わった場合は適用を停止します。

### 変更案を分岐させる

`world.what_if` は現在の World を一度推論して基準を作ります。同じ基準から複数案を試すなら `snapshot.what_if` でその推論を省けます。ブロックには明示した型と値、閉鎖、相異性、同一性、否定表明を引き継いだ編集用の World を渡します。推論した型・値・同一性は再計算します。

```ruby
require_relative "examples/cafe"

world = CafeDemo.new_world
CafeDemo.close_ingredients(world)
before = world.reason
milk = before.what_if { |copy| copy[:oat_latte].ingredients = [:espresso, :cow_milk] }
milk.diff[:oat_latte].removed_methods               # => [:allergy_badge]
before[:oat_latte].respond_to?(:allergy_badge)      # => true

blocked = before.what_if { |copy| copy.assert_not!(:oat_latte, :ingredients, :espresso) }
blocked.success?                                     # => false
blocked.after                                        # => nil
puts blocked.conflicts.first.to_text
```

結果は不変の `Onto::Preview` です。`before` は基準、`after` と `snapshot` は同じ変更後の結果です。成功時は `diff` と `explain` で変更を確認できます。採用した案をさらに編集するには `milk.after.to_world` で独立した World を作ります。元の World に変更が自動で反映されることはありません。

変更後の推論で不整合や投影時の入力エラーが起きると `after` と `diff` は `nil` になり、`issues` と `explain` に理由が残ります。`conflicts` は論理的不整合の根拠を返します。基準の推論に失敗した場合や、編集ブロック内で例外が起きた場合はその例外が呼び出し元に伝わります。ブロックや Ruby のフックがコピーの外で行った操作は取り消されません。

### 前の結果を使って型の再計算を減らす

```ruby
require_relative "examples/cafe"

w = CafeDemo::CafeOntology.new_world
w.individual(:milk, type: :Ingredient)
w.individual(:latte, type: :Drink).ingredients = [:milk]
w.individual(:tea, type: :Drink)
before = w.reason
w[:milk].assert_type!(:Dairy)
after = w.reason(previous: before)
after.incremental?                           # => true
after.recomputed_ids                         # => [:milk, :latte]
after.diff(w.reason).empty?                  # => true
```

同じスキーマの Snapshot を `previous:` で指定できます。編集前後の個体参照、否定した参照、相異性を双方向にたどり、変更とつながる個体群の型を計算し直します。未変更の個体群では証明を再利用します。事実の比較、関係の再構築、Ruby 個体の投影には全体に比例する処理が残ります。

キー、個体を指定した `has_value`、制約を含む複合式、独自の公理、同一性、出典登録の変更、全件に及ぶ変更などは全件推論に戻ります。この場合 `incremental?` は偽で `recomputed_ids` に全 ID が入ります。既定の `world.reason` は常に全件推論です。

## 有効期間付きの事実と指定日時の推論

[会員資格と価格の例](examples/timeline.rb) では、年明けに会員資格が切れ、コーヒーの価格が変わります。基準の World に個体を登録してから `world.timeline` でその時点のコピーを取ります。時点ごとに有効な明示事実を選び、通常の `World#reason` で推論します。

```ruby
require_relative "examples/shop"

world = ShopDemo.world
world[:aya].retract_type!(:Member) # 通年の会員という設定を外す
timeline = world.timeline
timeline.source(:members, name: "会員台帳")
change = Date.new(2027, 1, 1)
membership = timeline.assert_type(:aya, :Member, valid_from: Date.new(2026, 1, 1),
                                  valid_until: change, source: :members)
timeline.set(:coffee, :price, 650, valid_from: change)

before = timeline.reason(at: change - 1)
after = timeline.reason(at: change, previous: before)
before[:order].points                 # => 10
before[:coffee].price                 # => 500
after[:coffee].price                  # => 650
after.classify(:aya, :Member)         # => :unknown
after[:order].respond_to?(:points)    # => false
puts timeline.diff(from: change - 1, to: change).explain
```

- 開始を含み、終了を含みません。どちらか一方を省略すると、その側に期限を設けません。日単位は `Date`、時刻単位は `Time` または `DateTime` を使います。時刻は UTC でナノ秒まで扱い、同じ履歴で日付と混ぜることはできません。
- `assert_type` は既存の根拠に所属を追加します。期間が終わっても別の根拠があれば所属が残ります。明示的な非所属は `assert_not_type`、特定の値の否定は `assert_not` で登録します。有効な事実同士が矛盾すると、その時点の推論で `Onto::InconsistencyError` が発生します。
- `set` はその期間だけ基準値を置き換えます。複数値は一覧ごと指定し、列挙が完全な個体参照には `closed: true` を付けます。例は `timeline.set(:order, :items, [:coffee], closed: true, valid_from: change)` です。同じ個体の同じプロパティに値や閉鎖状態の異なる期間が重なると登録を拒否します。
- `timeline.active_facts(at: change)` は有効な期間付き事実を、`timeline.world_at(at: change)` は基準の事実も含む編集可能なコピーを返します。`timeline.remove(membership)` で登録を取り消せます。元の World と過去の Snapshot は変わりません。

### 期間の検査と保存

```ruby
contract = Onto.contract(timeline.schema) { responds_to :order, :points, provided_by: :Reward }
report = timeline.validate(contract, during: (change - 1)...(change + 7))
report.first_failure.at   # => 2027-01-01
timeline.save("history.json")
restored = timeline.schema.load_timeline("history.json")
restored.reason(at: change - 1)[:order].points # => 10
```

検査は範囲の始点と、その範囲内で事実が開始・終了する時点に行います。各失敗には `at` と、違反一覧 `violations` または推論時の例外 `error` が入ります。差分の `events` は比較の始点を除き終点を含むため、両端の推論結果が同じでも途中の変化を調べられます。

### 型やメソッドが有効だった期間を検索する

```ruby
require_relative "examples/timeline"

timeline = TimelineDemo.build
period = Date.new(2025, 1, 1)...Date.new(2028, 1, 1)
timeline.intervals(:order, type: :Reward, during: period)
timeline.intervals(:order, responds_to: :points, provided_by: :Reward, during: period)
# どちらも 2026-01-01...2027-01-01 を含む Range の配列
timeline.intervals(:aya, type: :Member, status: :unknown, during: period)
```

型の判定は既定の `:entailed`、反証済みの `:refuted`、未確定の `:unknown` を指定できます。同時刻の変更はまとめて推論し、出典や価格だけが変わって条件が成立し続ける区間は結合します。検索範囲の終端が `..` なら終点も検査します。不整合を含む場合は例外を送出します。問題の時点は `timeline.validate` で調べられます。

### 履歴と指定日時の Turtle

```sh
ruby -Ilib examples/timeline.rb --turtle > history.ttl
ruby -Ilib examples/timeline.rb --turtle 2027-01-01 > new_year.ttl
```

`timeline.to_turtle` は履歴全体を出力します。[W3C OWL-Time](https://www.w3.org/TR/owl-time/) の `time:hasTime` で事実の記述に期間を結び、開始・終了を `time:Instant` で表します。例えば会員資格の終了は次のように記述します（抜粋）。

```turtle
[] a onto:Membership ;
   rdf:subject :aya ; rdf:predicate rdf:type ; rdf:object :Member ;
   time:hasTime [ a time:Interval, onto:HalfOpenInterval ;
     time:hasEnd [ a time:Instant ; time:inXSDDate "2027-01-01"^^xsd:date ] ] .
```

有効期間の解釈、値の置換、基準値、出典には Onto の語彙（`urn:onto:timeline:`）を使います。指定日時の事実を選ぶ処理は Onto が行います。履歴の復元には JSON を使ってください。

外部の OWL 推論器には `timeline.to_turtle(at: change)` でその時点のスキーマと明示事実・閉鎖を渡します。`timeline.facts_to_turtle(at: change)` は事実と閉鎖だけを出力し、`schema.world_from_turtle` で読み込めます。いずれも推論で得た型は書き戻しません。

## 編集内容の保存と復元

`world.save(path)` で編集中の事実を、`snapshot.save(path)` で推論時点の入力を JSON ファイルに保存できます。どちらも同じ形式を使います。復元には同じスキーマの `load_world` を使い、必要な時点で `reason` を呼びます。

```ruby
require "tmpdir"
require_relative "examples/cafe"

world = CafeDemo.new_world
CafeDemo.close_ingredients(world)
before = world.reason
Dir.mktmpdir do |dir|
  path = File.join(dir, "menu.json")
  before.save(path)
  restored = CafeDemo::CafeOntology.load_world(path)
  before.diff(restored.reason).empty?   # => true
  restored[:oat_latte].ingredients = [:espresso, :cow_milk]
  restored.save(path)
end
```

保存対象は個体 ID、明示した型と値、閉鎖状態、個体間の相異性と同一性の宣言、非所属と値の否定、出典です。配列の順序、重複、一要素の配列、空配列、`nil` と未設定の違いも保ちます。推論した型・関係・根拠は復元後に計算します。Ruby のコードと語彙定義はアプリケーション側で管理します。編集途中の矛盾は保存でき、`reason` 時に検出します。

保存形式は明示した事実に応じて選びます。以下の形式はすべて読み込めます。複数の条件に該当する場合は番号の大きい形式を選びます。推論だけで得た同一性や否定は保存形式に影響しません。

| 形式 | 保存する条件 |
| --- | --- |
| `onto/world/1` | 同一性と否定の宣言がない |
| `onto/world/2` | 同一性の宣言があり、否定の宣言がない |
| `onto/world/3` | プロパティ値の否定がある。`negative` に個体 ID・プロパティ名・値の組を、`same` に明示した同一性を保存 |
| `onto/world/4` | 明示した非所属がある。`negative_types` に個体 ID と概念名の組を保存 |
| `onto/world/5` | 出典の登録がある。`sources` に登録情報、`citations` に明示した事実との対応を保存 |

保存先の親ディレクトリは事前に作成してください。書き込みは同じディレクトリの一時ファイルを経由し、既存ファイルを置き換えます。複数の書き手の排他制御や履歴管理はありません。

World、Snapshot、Timeline、通常・軽量の入力差分の JSON には `schema.fingerprint` を `schema_fingerprint` として記録します。読み込みでは保存形式、`prefix`、`version` とこの値を照合し、各値を検査します。指紋が異なる場合や項目のない旧ファイルは `ArgumentError` になります。JSON だけで定義を復元できないため、保存時のスキーマも保管してください。

指紋は名前空間、スキーマの版、概念と公理、キー、プロパティとその関係、語彙の語と上下関係を正規化して計算する SHA-256 です。注釈、Ruby のメソッド、検証プロファイルは対象外です。独自公理を保存に使うには、定義内容を表す安定した `schema_key` または `to_turtle_expr` が必要です。指紋の一致はファイルの真正性や任意の Ruby コードの動作を保証しません。

## スキーマの変更と既存データへの影響を調べる

[版の比較例](examples/upgrade.rb)では、旧版がコーヒーに完全一致する商品だけに `coffee_label` を付け、新版はカフェラテなどの下位語も対象にします。版番号を変えたため旧 JSON の直接読み込みはできませんが、旧版で読み込んだ事実を使って新版の挙動を試せます。

```ruby
require_relative "examples/upgrade"

comparison = UpgradeDemo::V1.diff(UpgradeDemo::V2)
comparison.storage_compatible?            # => false
comparison.storage_changes.map(&:path)    # => [[:version]]
puts comparison.explain

original = UpgradeDemo.sample
preview = comparison.preview(original)
puts preview.explain
if preview.success?
  preview.diff[:latte].added_types               # => [:CoffeeProduct]
  preview.diff[:latte].added_methods             # => [:coffee_label]
  preview.snapshot[:latte].coffee_label          # => "コーヒー商品"
  original[:latte].respond_to?(:coffee_label)    # => false
end
```

`old_schema.diff(new_schema)` は旧版から新版への差分を返します。`changes` の各項目は `path`、`kind`（`:added`、`:removed`、`:changed`）、`before`、`after`、`impact` を持ちます。追加・削除した定義は名前で一度だけ報告します。両方にある定義は項目ごとに比較します。

| `impact` | 比較する項目の例 |
| --- | --- |
| `:storage` | 名前空間・版の変更、概念・プロパティ・語彙・語の削除、値の型や参照語彙の変更、単一値への制限 |
| `:reasoning` | 親とその順序、公理、排他関係、逆関係、推移性、対称性・非対称性、反射性・非反射性、プロパティの排他性、`functional`、`inverse_functional`、`has_key`、プロパティ階層と連鎖、domain、range、語の上下関係 |
| `:api` | 公開メソッドの追加・削除・引数、プロパティの読み取りメソッド、配列への変換 |
| `:metadata` | タイトル、ラベル、語彙コード、非推奨・後継語、関連語や他の語彙との対応 |

`storage_compatible?` は `:storage` の変更が一つもないときに `true` を返します。未使用の語を削除した場合も保守的に `false` になります。逆に保存形式に影響がなくても、新しい公理によって型やメソッドが変わったり、矛盾が生じたりすることがあります。メソッド本体の変更、動的な振る舞い、スキーマ外で定義する検証プロファイルは比較対象外です。

### 定義変更で証明できる関係がどう変わるか

[価格の比較例](examples/semantic_diff.rb) では、商品ごとの価格を最大 1 個にし、予算の境界を 450 円から 500 円に変更します。変更前は 480 円と 550 円の両方が登録された商品があり得ます。変更後は `Cheap` と `Expensive` が排他的になります。

```ruby
require_relative "examples/semantic_diff"

before = SemanticDemo.menu(single_price: false, threshold: 450)
after  = SemanticDemo.menu(single_price: true, threshold: 500)
after.inferred_disjoint_with(:Cheap)            # => [:Expensive]
after.disjointness(:Cheap, :Expensive)          # => :entailed
puts after.explain_disjointness(:Cheap, :Expensive)

delta = before.semantic_diff(after)
delta.added_subsumptions   # => [[:Cheap, :Budget]]
delta.added_equivalences   # => [[:Budget, :Cheap]]
delta.added_disjointness   # => [[:Budget, :Expensive], [:Cheap, :Expensive]]
delta.newly_unsatisfiable  # => [:TwoPrices]
puts delta.explain
```

- `disjointness` は宣言と推論の両方を含み、証明できないときは `:unknown` を返します。`inferred_disjoint_with` と `inferred_axioms_to_turtle` では直接宣言した排他ペアと空概念による自明な排他性を省きます。推論したペアは Turtle では `owl:disjointWith`、図では `taxonomy_to_mermaid(inferred: true)` の点線で確認できます。
- `semantic_diff` は同じ名前空間のスキーマを比較します。`before.diff(after).semantic_diff` でも取得できます。包含は子・親の順、同値と排他は名前順のペアです。両方向の包含は同値としても報告します。証明できなくなった関係は `removed_subsumptions`、`removed_equivalences`、`removed_disjointness` で調べます。証明の消失だけでは反例の存在は分かりません。
- 関係の比較には両側に存在し、どちらでも空と判定されなかった概念を使います。名前の追加・削除は `added_concepts` と `removed_concepts`、共通の概念での所属不能の変化は `newly_unsatisfiable` と `no_longer_unsatisfiable` に分けます。名前の変更、Ruby メソッド本体の差や個体データの影響は推測しません。

### 新旧スキーマで同じ契約を検査する

変更前の契約を `ensure_contract:` に一つ、または配列で渡せます。例えば、下位語を含める定義を外すと、ラテでコーヒー商品のラベルを表示できなくなります。

```ruby
require_relative "examples/upgrade"

old, fresh = UpgradeDemo::V2, UpgradeDemo::V1
world = old.new_world
world.individual(:latte).category = :Latte
contract = Onto.contract(old) { responds_to :latte, :coffee_label }
preview = old.diff(fresh).preview(world.reason, ensure_contract: contract)
p preview.before_contract_violations           # => []
p preview.contract_violations.map(&:property)  # => [:coffee_label]
p preview.success?                             # => false
```

- `before_contract_violations` は旧版の全違反、`contract_violations` は新版の全違反です。新版で違反が残ると `issues` に `:contract` を記録し、`success?` は偽になります。推論が成功した場合は `after` と `diff` を参照できます。
- 契約が参照する概念・プロパティの削除、値の型や語彙の変更などは `:contract_migration` です。契約移行・事実の移行・再推論に失敗して検査できない場合は `contract_violations` が nil になります。
- `contract.for_schema(fresh)` で同じ名前空間の新定義用の契約を作れます。定義ブロックは再実行せず、`each_instance_of` で保護した以前の ID も引き継ぎます。

### 保存済みのデータで試す

直接読み込めるかは `comparison.directly_loadable?` で調べます。[価格条件を変える例](examples/schema_guard.rb) では、500 円未満から 400 円未満へ変えると、項目の構造が同じため `storage_compatible?` は真でも、指紋が変わるため `directly_loadable?` は偽です。旧定義で読み込み、移行後の判定を確認してから別ファイルに保存します。

旧版で `original = UpgradeDemo::V1.load_world("menu-v1.json").reason` としてから `comparison.preview(original)` を実行します。明示した型、値、閉鎖、相異性と同一性の宣言を新版の一時的な World に写し、新しいスキーマで推論します。変更前のスナップショットやファイルには書き込みません。通常の `snapshot.diff` は同じスキーマ同士に限定されます。

失敗した場合は `preview.snapshot` と `preview.diff` が `nil` になり、`preview.issues` に `stage`、`id`、`field`、`message` が入ります。名前空間の変更は `:schema`、未定義の型・語や値の変換が必要な場合は `:facts`、再推論による矛盾は `:reasoning` です。語の名前が同じでも別の語彙への読み替えは行いません。

再推論で不整合が見つかると、`preview.conflicts` にも例外と同じ形式の根拠が残ります。成功時や事実の変換に失敗した場合は空配列です。

成功後は `preview.snapshot` に新版の検証プロファイルを適用できます。移行する場合は確認後に `preview.snapshot.save("menu-v2.json")` で別ファイルに保存し、新版の `load_world` で編集を再開できます。

## SPARQL でスナップショットを検索する

アプリケーションの Gemfile に次の行を追加して `bundle install` を実行します。ローカルへの JSON 保存・復元のみなら追加の依存 gem は不要です。

```ruby
gem "rdf-turtle", "~> 3.3"
gem "sparql", "~> 3.3"
```

```ruby
require_relative "examples/cafe"

world = CafeDemo.new_world
CafeDemo.close_ingredients(world)
snapshot = world.reason
query = "ASK { :oat_latte a :DairyFree }"
snapshot.sparql(query)                    # => true
snapshot.sparql(query, inferred: false)   # => false

rows = snapshot.sparql(<<~SPARQL)
  SELECT ?drink ?price WHERE {
    ?drink a :DairyFree ; :price ?price .
    FILTER (?price > 500)
  }
SPARQL
rows.map { |row| [row[:drink].to_s, row[:price].object] }
# => [["http://example.org/cafe#oat_latte", 850]]
```

`SELECT` は `RDF::Query::Solutions`、`ASK` は Ruby の真偽値を返します。`:` はスキーマの名前空間です。`rdf:`、`rdfs:`、`owl:`、`xsd:`、`skos:`、`dcterms:` も定義済みです。既定の検索対象はスキーマ、語彙、明示した事実、閉鎖公理、Onto が推論した型・祖先・関係です。`inferred: false` では `snapshot.to_turtle` の内容に限定します。

クエリごとにメモリ上にグラフを作ります。`snapshot.to_rdf_graph` で独立した RDF グラフを直接取得する場合、既定では Turtle と同じ内容で、`inferred: true` で推論結果も含められます。どちらも元のスナップショットや保存データには影響しません。

ローカルの `SELECT` と `ASK` が対象です。`FROM`、`SERVICE`、更新、外部エンドポイントへの接続には対応しません。実行時間やメモリ使用量の制限はないため、アプリケーションで管理するクエリを使ってください。

## 主材料から商品の由来をたどる

オブジェクトプロパティに階層、対称性、連鎖を指定できます。[原料の例](examples/origins.rb)では、主材料を材料の一種として扱い、材料の原料から商品の由来を推論します。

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

[地域の例](examples/regions.rb)では「京都は関西にある」「日本は関西を含む」の二つを登録します。`inverse_of` から「関西は日本にある」が分かり、`transitive: true` から「京都は日本にある」が分かります。国に属する地域は `InsideCountry` に分類され、`country_badge` が使えます。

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

### 朝番に入らないことを明示する

特定の値を否定できます。[シフトの例](examples/shifts.rb) では、朝番を担当する人にだけ `Opener` の `duty` メソッドが付きます。彩の朝番は明示的に否定します。圭は朝番に入れないと登録されているので、担当と勤務不可の排他性から朝番の担当を否定できます。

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

`intersection_of`（積集合）で、同じ個体がすべての条件を満たすことを指定できます。[特典の例](examples/picks.rb) では「コーヒーか紅茶で、かつ無糖」を一つの式にまとめています。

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

[組み合わせの例](examples/combinations.rb) では、豆を含む飲み物が季節商品か販促対象なら `badge` を提供します。

```ruby
concept :Special do
  equivalent_to intersection_of(:Drink, some_values_from(:items, is_a: :Bean),
                                union_of(:Seasonal, has_value(:promo, true)))
  def badge = "special"
end
```

`Special` への明示的な所属から `Drink` と豆の存在を導けます。どの豆かは選びません。季節商品への非所属も分かれば、残った枝から `promo = true` を導きます。`complement_of(has_value(:promo, true))` はその値の否定であり、未入力だけでは成立しません。存在・全称・個数・値・データ範囲の制約を組み合わせられます。複合式のあらゆる論理的帰結を列挙する機能はありません。

### 「店内または持ち帰り」と「店内ではない」を組み合わせる

名前付きの概念を `union_of`（和集合）と `complement_of`（補集合）で組み合わせられます。[注文方法の例](examples/service.rb) では、店内注文と持ち帰り注文はどちらも `Order` に属します。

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

`sub_class_of` に `some_values_from`、`all_values_from`、`has_value`、`min_cardinality` を指定できます。[ラテの例](examples/latte.rb) では、ラテに必要な材料と、看板ラテで使う特定のショットを分けて定義しています。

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

`all_values_from` に `is_a:` を指定できます。[図書リストの例](examples/library.rb) では、`BookList` を「項目がすべて書籍であるコレクション」と定義します。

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

`some_values_from` と `all_values_from` の `is_a:` に `union_of` または `complement_of` を指定できます。[飲み比べセットの例](examples/tasting.rb) では次の条件を使います。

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

オブジェクトプロパティの `some_values_from` と `all_values_from` の `is_a:` に、さらに `some_values_from` を書けます。[注文と豆の例](examples/roasts.rb) では、途中の商品に専用の概念を定義せず、注文に二つのメソッドを追加します。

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

オブジェクトプロパティの `is_a:` に `some_values_from` と `all_values_from` を組み合わせて複数段書けます。[注文と材料の例](examples/pantry.rb) では「植物性の商品が少なくとも一つある」と「全商品で乳製品を使わない」を別々に判定します。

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

### 価格の範囲や商品名の長さで分類する

整数の大小と文字列の長さを概念の条件に使えます。[価格の例](examples/prices.rb) では、商品の価格に 500 円未満のものが一つでもあれば `Cheap` に分類します。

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

### リテラルの機能性と個数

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

### 候補と必要数から値を確定する

[注文の例](examples/forced_values.rb) は `ruby -Ilib examples/forced_values.rb` で実行できます。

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

### 追加商品とセット注文の個数を推論する

[セット注文の例](examples/party_set.rb) を `ruby -Ilib examples/party_set.rb` で実行できます。`extras` は `items` の下位プロパティで、追加商品はすべて注文商品に含まれます。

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

### 個数から商品の型を推論する

[メニューの例](examples/menu_bounds.rb) は `ruby -Ilib examples/menu_bounds.rb` で実行できます。次の注文では、商品が最大 2 個で、飲み物が最低 2 個必要です。商品一覧を閉じていなくても、すべての商品が飲み物だと分かります。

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

### 有料品と特典の個数から、品物の扱いを決める

[ギフトセットの例](examples/gift_set.rb) では、`paid_items`（有料品）と `gifts`（特典）はどちらも `items` の下位プロパティです。同じ注文で同じ品物を両方に含めることはできないと `disjoint_with` で宣言しています。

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

### 飲み物だけに個数制限がある注文

[飲み物の特典の例](examples/drink_offer.rb) では、有料品と特典が排他的です。有料の飲み物が最低 2 杯で、飲み物全体が最大 2 杯なら、無料の飲み物を追加する余地はありません。ケーキは飲み物の上限に含めません。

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

### 最小個数制約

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

### 上限と厳密個数

`max_cardinality(:items, 2)` と `exact_cardinality(:items, 2)` を `equivalent_to` と `sub_class_of` に指定できます。対象はオブジェクトプロパティで、個数は 0 以上の整数です。

[注文の例](examples/orders.rb)では、商品が 2 個以下の注文を `SmallOrder`、ちょうど 2 個の注文を `PairOrder` と定義します。ラテとケーキの ID を二つ登録した段階では、個数は確定しません。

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

### セットの中で飲み物だけを数える

個数制約に `is_a:` を指定できます。[セットメニューの例](examples/sets.rb) では、デザートの数にかかわらず飲み物がちょうど 2 杯なら割引を適用します。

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

### コーヒーと紅茶を合わせて 2 杯なら割引する

`min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` に `union_of` と `complement_of` を指定できます。[割引の例](examples/flights.rb) では、コーヒーと紅茶の両方に属するブレンド 1 杯も、合わせて 1 杯と数えます。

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

### 注文の中に飲み物がちょうど 2 杯のセットがあるか調べる

`some_values_from` と `all_values_from` の `is_a:` に `min_cardinality`、`max_cardinality`、`exact_cardinality` を指定できます。[セット注文の例](examples/bundles.rb) では、各セットの中で `Drink` に属する個体だけを数えます。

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

### 条件を満たす飲み物を数える

`min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` に、存在制約、全称制約、個数制約を指定できます。[トレイの例](examples/trays.rb) では、内側の条件を飲み物ごとに判定し、外側で該当する飲み物を数えます。1 杯にコーヒーが 2 ショット入っていても、コーヒー入りの飲み物は 1 杯です。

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

### 購入者の別名と同一性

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

### 店舗と会員番号で同じ会員を見つける

同じ参照先を持つ個体を `inverse_functional: true` で、特定の概念に属してキーを共有する個体を `has_key` で同一と推論できます。[会員照合の例](examples/members.rb) では、まず店舗の登録先から二つの店舗 ID が同じ店舗だと分かります。その店舗で会員番号が一致するため、アプリと店頭の ID も同じ会員だと分かります。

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

### 同一人物の ID を明示して撤回する

`world.assert_same!(a, b)` で、二つの ID が同じ個体を指すと宣言できます。[会員の例](examples/accounts.rb)ではオンライン、アプリ、店頭の 3 ID が同一人物を指します。オンライン ID にだけ会員の型を登録すると、店頭で発行したレシートにもポイントが付きます。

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

### プロパティ

| 宣言 | 値 | 閉鎖 |
| --- | --- | --- |
| `property :ingredients, multiple: true` | 個体 ID の配列。個体オブジェクトも代入時に ID に変換 | 可 |
| `property :supplier, type: :object` | 個体参照。型の省略時もこの扱い | 可 |
| `property :price, type: :integer` | 整数 | 不可 |
| `property :note, type: :string` | 文字列 | 不可 |
| `property :available, type: :boolean` | 真偽値 | 不可 |

`multiple: true` は単一値も配列に変換し、`multiple: false` は配列を拒否します。省略時は与えた形を保ちます。`id` や `all_types` など既存の公開メソッドと同じプロパティ名は使えません。

### 説明と出力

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

### Turtle で事実を受け渡す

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

## 開発

```sh
bundle install
bundle exec rake test
bundle exec rake build
```

テストには Minitest を使います。ビルドした gem は `pkg/` に出力されます。`ruby script/check_gem.rb` は一時ディレクトリにこの gem をインストールし、同梱例と保存・再推論を検査します。[公開 API](API.md) に利用側で確認する項目をまとめています。

### W3C の OWL 2 テスト

`bundle exec rake w3c` で [W3C の承認済みケース](https://www.w3.org/2009/11/owl-test/approved/) から選んだ 98 件を、元の識別子付きで実行します。通常の `bundle exec rake test` にも含まれ、実行時にネットワークや Java は不要です。

含意 64 件、非含意 3 件、不整合 28 件、整合性 3 件を検査します。対象は型の継承、積集合・和集合・補集合、排他性、個体の相異性と同一性、型を指定した場合を含む個数制約、上限 1・逆機能性・キーから導く同一性、逆関係・対称性・非対称性・推移性、反射性・非反射性、プロパティの階層・同値性・連鎖・排他性、否定表明、domain・range、`has_value`、`some_values_from`、`all_values_from`、入れ子の存在制約、整数の範囲制約です。OWL 2 全体の適合性や RDF/XML の読み込み機能は検査しません。[対象の選び方と再生成手順](test/w3c/README.md) を参照してください。

### pySHACL との比較

任意の開発用検証です。Python で pySHACL を利用できる環境で `ruby -Ilib script/check_shacl.rb` を実行します。`PYTHON` で実行ファイルを指定できます。入力 96 通りについて、クラスを指定した検証と対象個体を列挙した検証の両方で Ruby の合否と比較します。

### HermiT との比較

JDK 17 と Maven を使える環境で `bundle exec rake hermit` を実行します。初回は Maven が HermiT 1.4.5.519 などを取得します。通常のテストと gem の利用には Java は不要です。

全称制約の含意、複数の商品に共通する材料、会員資格の期限前後に選ばれた事実などの固定例 145 件に加え、既定では乱数シード 1729 でカフェ、原料、注文、会員、セットメニュー、価格、注文方法、飲み比べセット、2 杯割引、地元産の豆、注文と材料、セット注文、注文確認、特典、トレイ、会員照合、シフト、商品コード、値が確定する注文、追加商品のある注文、メニューの個数制約、ギフトセット、飲み物の特典の例と、定義を変えた小さなスキーマを各 64 件生成します（合計 1,681 件）。`COUNT` はそれぞれの生成件数です。

メニューの例では商品の型、全体と型別の上下限、和集合による全称制約、閉鎖、相異性、同一性を組み合わせます。全商品が飲み物かどうか、ケーキの上限、飲み物の下限などについて、所属と非所属を別々に比較します。

追加商品の例では閉鎖の有無、否定する候補、相異性・同一性、購入者、個数制約の組み合わせを変えます。追加商品と購入者、逆方向の購入履歴を値ごとに照合し、個数による分類やその反証も調べます。

注文の支払い状態・価格・購入者、商品コード・有効フラグ、価格・ラベルの候補は、値ごとに `classify_value` の三値を比較します。HermiT では個体がその値を持つという条件と、その補集合をそれぞれ検査します。どちらも可能なら未確定です。問い合わせの候補は検査用の別ファイルで渡すため、Turtle の事実は増えません。

[分類の例](examples/classification.rb) と生成したスキーマでは、所属不能、全概念間の包含、排他性を HermiT と照合します。包含は子と親の補集合との積集合、排他性は 2 概念の積集合が空かどうかで判定します。両方向の包含が成立すれば同値です。生成時には定義順、価格の範囲、個数、機能性、排他宣言を変えます。さらに各概念を明示した個体を独立した World に作り、型の三値判定や不整合がスキーマの判定と一致することを確認します。

推論前の `world.to_turtle` を HermiT に読み込ませ、不整合の有無と、整合している場合は名前付きの型、個体間の参照、異なる ID 間の同一性を比較します。各型への所属は、個体がその型の補集合に属することが不可能かどうかで検査します。カフェの乱数例と逆向き推論の回帰例、明示した非所属の例、クラス式と制約の組み合わせ、注文方法、地元産の豆、注文と材料、セット注文、注文確認、特典、トレイ、シフト、商品コード、会員資格の期限前後の各例では全概念について、2 杯割引の例では Coffee、Tea、Drink、Sweet について、所属が不可能かどうかも別に検査します。シフトの例では、個体間の各参照を仮定して不整合になるかも調べ、`classify_value` の否定と照合します。型の非所属は `classify` の `:refuted` と照合し、非所属と未確定を区別します。同一性も個体の組ごとに、二つの ID が別個体であることが不可能かどうかで検査します。差があれば最初の入力を Turtle で表示して失敗します。これらの例での一致は OWL 2 全体の完全性を保証するものではありません。

```sh
bundle exec rake hermit SEED=7921 COUNT=300
bundle exec rake benchmark
```

不整合のケースでは、Onto の各矛盾に根拠があり、文章と Mermaid に出力できることも検査します。HermiT と比較する対象は不整合の有無です。

### 公理の組み合わせを生成して検査する

`bundle exec rake hermit_fuzz` は上の照合とは別に [生成器](script/hermit_cases.rb) で公理の構造を変えます。6 概念、2 個体参照プロパティ、3 個体を使い、深さの上限を 2〜3 にして式を再帰的に組み立てます。対象は `sub_class_of`、`equivalent_to`、排他性、存在・全称・値・個数制約、和集合、積集合、補集合です。定義間の循環を避けながら宣言順を変え、個体の型、参照、閉鎖、相異性も生成します。

同じ入力からスキーマだけの Turtle と、明示事実を含む Turtle を作ります。前者では所属不能・包含・排他性、後者では整合性を検査し、整合していれば 3 個体 × 6 概念の `:entailed`、`:refuted`、`:unknown` を比較します。差があれば終了コードは非ゼロです。`missing` は Onto が未確定にとどまったもの、`unsound` は HermiT が支持しない断定、`consistency` は整合性の差を示します。

```sh
bundle exec rake hermit_fuzz SEEDS=0,1729 COUNT=64
bundle exec rake hermit_fuzz SEED=1736 COUNT=1 VERBOSE=1 SHRINK=1
```

`SEEDS` の各開始値から 1 ずつ増やして `COUNT` 件ずつ調べ、重複は除きます。既定では 0 と 1729 から各 64 件、合計 128 件です。GitHub Actions の手動実行ではさらに実行 ID から 64 件を追加します。差が出た行の `SEED` と `COUNT=1` で単独再現できます。`SEEDS` を同時に指定するとそちらが優先されます。

`SHRINK=1` は差のある入力ごとに一つの問い合わせを選び、両推論器の判定が同じまま残る範囲で、公理・事実の削除、部分式への置換、個数の引き下げを繰り返します。これらの操作でさらに縮められなくなった例を `tmp/` 以下に JSON と Turtle で保存します。全候補中の最小サイズは保証しません。表示された `CASE=...` を `bundle exec rake hermit_fuzz` に渡せば、生成器が変わっても JSON から再実行できます。[回帰テスト](test/hermit_cases_test.rb) にはこの方法で縮小した例を含めています。

### 推論の性能

初回の分類後は、型が増えた個体とその型に依存する参照元を再検査します。最小個数と厳密個数の判定では、比較する個体の参照先も依存関係に含めます。依存先を宣言していない拡張公理がある場合は全件を再検査します。この索引は `reason` の呼び出しごとに必要になった時点で作ります。

スキーマの確定時に [定義の索引](lib/onto/definition_index.rb) を作ります。リテラルまたは語彙に対する `has_value` が唯一の制約である概念について、明示値・推論値・否定表明から判定候補を選びます。下位語、同一個体から受け取った値、排他なプロパティから導いた否定も対象です。親への所属は検査します。個体参照や全称のデータ範囲があるプロパティは、値がなくても反証できるため、この絞り込みを適用しません。

排他性の検査は、型と祖先に関係するペアを宣言順で調べます。投影では同じ型構成の `extend` 順を一つの Snapshot 内で共有し、各個体に対して `extended` フックを実行します。

`ruby -Ilib benchmark/reason.rb 3000 5 100` で個体数、計測回数（正の奇数）、コード定義数または排他ペア数を指定できます。スキーマと World の構築後に `world.reason` を 1 回実行してから、推論と投影の時間と割り当てオブジェクト数の中央値を測ります。

計測結果は実行環境や定義によって変わります。[計測スクリプト](benchmark/reason.rb) では、個体の登録順、語彙、商品コード、排他関係などの条件を変えて比較できます。

推論は [Reasoner](lib/onto/reasoner.rb)、定義全体の条件は [ConceptMeta](lib/onto/concept.rb) が扱います。公理を追加するときは [AllValuesFromNot](lib/onto/axioms/all_values_from_not.rb) を参考に、判定・成立時の根拠（`evidence`）・未成立の説明・Turtle 式・Mermaid の線を同じクラスにまとめます。型の追加によって成立済みの判定が覆らないようにし、矛盾の検査は不動点に到達してから行います。

## ライセンス

[Apache License 2.0](LICENSE)
