# 仮編集・差分・マージ

## 編集による影響を比較する

```ruby
require_relative "examples/cafe"

world = CafeDemo.new_world
CafeDemo.close_ingredients(world)
before = world.reason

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

## 同名メソッドの競合を仮編集で確認する

編集中の World を変更せずに、事実を変えた場合の推論結果を `what_if` で比較できます。[割引の例](../examples/offers.rb) では会員割引とクーポンがそれぞれ `offer` を定義しています。注文にクーポンを足すと、両方の型に所属したまま、呼ばれるメソッドの提供元が変わります。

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

## 矛盾がある World の入力差分を調べる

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

## 入力差分を適用し、取り消す

`changes.apply_to(world)` で変更を確定し、`changes.reverse.apply_to(world)` で取り消せます。[監査の例](../examples/audit.rb) では、会員情報の修正後にコーヒーの価格だけを変更し、元の価格に戻します。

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

## 入力差分を JSON に保存して後から適用する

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

## 変更した項目だけを保存する

`changes.save(path, compact: true)` は変更した項目の旧値・新値と変更前後の照合値を `onto/fact-diff/2` に保存します。`schema.load_fact_diff(path, base: local)` には変更前と同じ明示事実を持つ World が必要です。未変更の項目も含めて SHA-256 で照合し、不一致なら `ArgumentError` になります。照合値は署名ではありません。配列は項目ごと保存し、読み込み後の差分は通常どおり前後の全事実を保持します。

## 分岐した二つの編集を統合する

共通の基準 `base` と同じスキーマの `local`、`remote` を三方向で比較できます。比較時にはどの World も変更しません。[注文の修正から軽量差分の適用までの実行例](../examples/revision.rb) は `ruby -Ilib examples/revision.rb` で試せます。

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

## 競合する変更を一つずつ選ぶ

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

## 変更案を分岐させる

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

## 前の結果を使って型の再計算を減らす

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
