# 検索と入力検証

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
