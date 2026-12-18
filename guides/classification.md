# 判定と根拠

## 所属・非所属・未確定を区別する

`snapshot.classify(id, concept)` は次のいずれかを返します。第 1 引数には個体の ID または個体を渡せます。

| 判定 | 意味 | `instance_of?` | `disjoint_from?` |
| --- | --- | --- | --- |
| `:entailed` | 所属を証明できた | true | false |
| `:refuted` | 非所属を証明できた | false | true |
| `:unknown` | Onto の規則ではどちらも証明できなかった | false | false |

## 未確定の判定を調べる

`:unknown` は **Onto が今回の推論で所属も非所属も証明できなかった** という結果です。次の二つの状況が含まれます。

- **事実からは決まらない。** ラテの材料としてオーツ麦だけが登録され、一覧が開いているとします。材料がオーツ麦だけでも、ほかに牛乳が入っていても、登録した事実と矛盾しません。
- **論理的に決まっていても、Onto の規則では導けない。** Onto は前向き推論で扱える範囲の規則を適用します。すべての場合分けを試すわけではありません。

まず `snapshot.classification(id, concept)` の `status` と `evidence` を確認します。未確定なら根拠の `kind` は `:unproven` です。`snapshot.explain_not(id, concept)` で、一覧の未閉鎖や参照先の未登録など、所属を導くために確認できなかった条件を読めます。これだけでは二つの状況を区別できません。一覧を閉じるのは、値をすべて確認したときだけにします。

### 同じ事実で二つの状況を比べる

顧客が「会員または特典対象」で、かつ「非会員または特典対象」だとします。会員なら後者の条件から、非会員なら前者の条件から、どちらにしても特典対象です。会員かどうかは決まりません。

```ruby
require "onto"

shop = Onto.define(prefix: "https://example.org/shop#") do
  concept :Member
  concept :Eligible
  concept :Customer do
    sub_class_of union_of(:Member, :Eligible)
    sub_class_of union_of(complement_of(:Member), :Eligible)
  end
end
world = shop.new_world
world.individual(:aya, type: :Customer)
snapshot = world.reason
p snapshot.classify(:aya, :Member)   # :unknown
p snapshot.classify(:aya, :Eligible) # :unknown
```

### 必要なときだけ HermiT で照合する

リポジトリのルートで上の例に続けて実行します。照合には JDK 17 と Maven が必要です。初回は Maven が依存ライブラリを取得します。通常の `world.reason` は Java を使いません。

```ruby
require_relative "script/hermit"

p HermitComparison.verify_unknown(snapshot, :aya, :Member)   # :both_possible
p HermitComparison.verify_unknown(snapshot, :aya, :Eligible) # :entailed
```

[照合スクリプト](../script/hermit.rb) は `snapshot.to_turtle` を一時ディレクトリに書き出し、HermiT で所属を仮定した場合と非所属を仮定した場合の整合性を別々に調べます。

| 照合結果 | 書き出した OWL で分かること |
| --- | --- |
| `:both_possible` | どちらの仮定でも整合する。結論を決めるには追加の情報が必要 |
| `:entailed` | 非所属を仮定すると矛盾する。所属が導ける |
| `:refuted` | 所属を仮定すると矛盾する。非所属が導ける |
| `:inconsistent` | 仮定を加える前から不整合がある。まず定義と事実を確認する |

照合対象は `classify` が `:unknown` を返した個体と概念の組です。ほかの判定を渡すと `ArgumentError` になります。実行失敗時は例外が発生します。結果はスナップショットやメソッドに反映されません。照合結果は HermiT が扱える OWL に限って解釈してください。Ruby のメソッドや入力検証の条件は含みません。

## 注文の判定に非所属を使う

[注文を確認する例](../examples/review.rb) では、注文に `DairyFree` に属さない商品が少なくとも一つあると `NeedsReview` を導きます。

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

## 不整合の原因をたどる

`Onto::InconsistencyError#conflicts` で、不動点で検出した矛盾を個別に調べられます。[不整合の例](../examples/conflicts.rb) では、乳製品不使用と明示したラテの材料を牛乳に変更します。材料の一覧が未閉鎖でも、牛乳が一つあれば反例になります。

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

## 型とメソッドの根拠をたどる

```ruby
require_relative "examples/cafe"

world = CafeDemo.new_world
CafeDemo.close_ingredients(world)
before = world.reason

puts before.explain(:oat_latte, :DairyFree)
puts before.explain_method(:oat_latte, :allergy_badge)
proof = before.evidence(:oat_latte, :DairyFree)
proof.kind             # => :inferred
proof.to_h[:premises].map { |p| p[:kind] }
# => [:asserted, :all_values_from_not]
puts proof.to_mermaid
```

型の根拠は `:asserted`（明示）、`:inherited`（継承）、`:inferred`（推論）、`:refuted`（非所属）、`:unproven`（未確定）などで区別します。導出に複数の経路がある場合は、最初にその型を得た根拠を記録します。`proof.to_text` と `proof.to_mermaid` は前提を再帰的に表示し、共通部分を一度だけ展開します。`explain_method` は実際に選ばれた公開メソッドの提供元から根拠をたどります。概念が提供する公開メソッドが見つからない場合は `ArgumentError` になります。

## 材料の確認を撤回したときの判定と出典

[出典の例](../examples/provenance.rb) は `ruby -Ilib examples/provenance.rb` で実行できます。原材料メーカーから「乳製品ではない」と確認できたことを明示し、レシピ台帳を材料一覧と閉鎖の出典にします。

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

## 同じ結論を別の根拠で支えられるか

[出典の監査と編集の例](../examples/audit.rb) は `ruby -Ilib examples/audit.rb` で実行できます。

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

## 所属できない概念を調べる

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

## 定義から包含・同値・冗長性を調べる

[分類の例](../examples/classification.rb) では、価格が整数なので「500 円未満」と「499 円以下」が同値です。「300 円以上、500 円未満」はどちらにも含まれます。個体を登録する前に調べられます。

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

## 定義から得た包含・排他性を個体に適用する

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

## 業務ルールをテストする

`Onto.spec` で期待する三値の判定やメソッドを検査できます。[カフェのテスト例](../examples/cafe_spec.rb) は `ruby -Ilib examples/cafe_spec.rb` で実行できます。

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
