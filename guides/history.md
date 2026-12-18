# 有効期間・保存・スキーマ変更

## 有効期間付きの事実と指定日時の推論

[会員資格と価格の例](../examples/timeline.rb) では、年明けに会員資格が切れ、コーヒーの価格が変わります。基準の World に個体を登録してから `world.timeline` でその時点のコピーを取ります。時点ごとに有効な明示事実を選び、通常の `World#reason` で推論します。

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

[版の比較例](../examples/upgrade.rb)では、旧版がコーヒーに完全一致する商品だけに `coffee_label` を付け、新版はカフェラテなどの下位語も対象にします。版番号を変えたため旧 JSON の直接読み込みはできませんが、旧版で読み込んだ事実を使って新版の挙動を試せます。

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

[価格の比較例](../examples/semantic_diff.rb) では、商品ごとの価格を最大 1 個にし、予算の境界を 450 円から 500 円に変更します。変更前は 480 円と 550 円の両方が登録された商品があり得ます。変更後は `Cheap` と `Expensive` が排他的になります。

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

直接読み込めるかは `comparison.directly_loadable?` で調べます。[価格条件を変える例](../examples/schema_guard.rb) では、500 円未満から 400 円未満へ変えると、項目の構造が同じため `storage_compatible?` は真でも、指紋が変わるため `directly_loadable?` は偽です。旧定義で読み込み、移行後の判定を確認してから別ファイルに保存します。

旧版で `original = UpgradeDemo::V1.load_world("menu-v1.json").reason` としてから `comparison.preview(original)` を実行します。明示した型、値、閉鎖、相異性と同一性の宣言を新版の一時的な World に写し、新しいスキーマで推論します。変更前のスナップショットやファイルには書き込みません。通常の `snapshot.diff` は同じスキーマ同士に限定されます。

失敗した場合は `preview.snapshot` と `preview.diff` が `nil` になり、`preview.issues` に `stage`、`id`、`field`、`message` が入ります。名前空間の変更は `:schema`、未定義の型・語や値の変換が必要な場合は `:facts`、再推論による矛盾は `:reasoning` です。語の名前が同じでも別の語彙への読み替えは行いません。

再推論で不整合が見つかると、`preview.conflicts` にも例外と同じ形式の根拠が残ります。成功時や事実の変換に失敗した場合は空配列です。

成功後は `preview.snapshot` に新版の検証プロファイルを適用できます。移行する場合は確認後に `preview.snapshot.save("menu-v2.json")` で別ファイルに保存し、新版の `load_world` で編集を再開できます。
