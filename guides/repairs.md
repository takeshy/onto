# 修正案の探索と契約

## 不整合を解消する撤回案を調べる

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

## 検証して編集を確定する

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

## 出典の信頼度と業務への影響で修正候補を並べる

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

## 選んだ修正案を元の World に適用する

上の例で選んだ候補を `report.apply_to` で適用できます。[監査の実行例](../examples/audit.rb) では、会員登録を保護し、誤って入力した非会員の宣言を撤回してポイントを復元します。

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

## 編集が入った後に同じ修正案を再確認する

`report.recheck(world, candidate)` で、以前選んだ修正案が最新のデータでも使えるかを調べられます。[監査の例](../examples/audit.rb) では、会員情報の修正案を検討中にコーヒーの価格が変わります。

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

## 修正後も必要な型・メソッド・事実を指定する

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

## 推論結果を契約として検査する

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

## メソッド提供元、値、個体群を検査する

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

## 契約を満たす修正候補を探す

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
- [契約、マージ、修正を組み合わせた例](../examples/guarantees.rb) は `ruby -Ilib examples/guarantees.rb` で実行できます。

## 業務検証まで満たす修正と確認元の記録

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

## 探索を終えた理由と試行回数

`report.explain_failure` は候補がないときに、元の違反や不整合、使用できないメソッドを定義した概念の未成立理由、除外・失敗の具体例を返します。すでに解決済みの場合と候補がある場合は nil です。`report.diagnostics` には次の情報があります。

| 項目 | 意味 |
| --- | --- |
| `stop_reason` | 解決済み `:resolved`、編集なし `:no_edits`、指定範囲を探索済み `:exhausted`、試行上限 `:max_trials`、候補数上限 `:limit` |
| `eligible_count`、`excluded` | 試せる編集数、保護・許可範囲などによる除外件数 |
| `rejected`、`examples` | 失敗・省略した組の理由別件数と、理由ごとの最初の具体例 |
| `inference_counts` | 試行中に正常に返った Snapshot の全件推論と差分推論の回数。初回の推論や投影失敗は含みません |

違反した項目や証明、対象個体と参照関係を使って試行順を決めます。単独で成功した編集は以後の組から除きます。入力が整合し、変更の影響を分離できる場合は差分推論を再利用します。試行上限に達したときは、探索順によって見つかる案が変わることがあります。探索完了は指定した編集・件数の範囲に限ります。

[一連の実行例](../examples/recovery.rb) は `ruby -Ilib examples/recovery.rb`、無関係な候補を先に並べた比較は `ruby -Ilib benchmark/repairs.rb` で試せます。
