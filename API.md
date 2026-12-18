# Onto の公開 API

0.65 系でアプリケーションから利用する入口をまとめます。具体的な引数と例は [README](README.md) を参照してください。

| 用途 | 入口 |
| --- | --- |
| 合成 | `Onto.fragment`、`Onto.define(prefix:, fragments:)`、`import`、`schema.fragments` |
| 差分推論 | `world.reason(previous: snapshot)`、`snapshot.incremental?`、`snapshot.recomputed_ids` |
| 修正候補 | `world.repairs`、結果の `conflicts`、`candidates`、`truncated?`、`trials` |
| 契約を満たす修正 | `world.repairs_for(contract, add: [], retract: nil, require_valid: false)`、`violations`、`resolved?`、`candidates`、`recheck`、`apply_to` |
| 修正の診断 | `report.explain_failure`、`report.diagnostics` の `stop_reason`、`eligible_count`、`excluded`、`rejected`、`examples`、`inference_counts` |
| 修正時の保護 | `protect_types:`、`protect_methods:`、`protect_facts:`、`protect_sources:`、候補の `opened_properties`、`added_types`、`added_methods` |
| 推論結果の契約 | `Onto.contract(schema)`、`entails`、`refutes`、`unknown`、`responds_to(id, method, provided_by: nil)`、`entails_value`、`refutes_value`、`unknown_value`、`each_instance_of(type, baseline: nil)`、`contract.validate(snapshot)`、`ensure_contract:` |
| 修正案の適用 | `report.apply_to(world, candidate, validate: nil, strict_methods: false, ensure_contract: nil, confirmed_by: nil)`、`world.same_facts?(other)`、`Onto::StaleWorldError` |
| 修正案の再確認 | `report.recheck(world, candidate)`、`Onto::Repairs::Recheck` の `status`、`matched?`、`previous`、`report`、`candidate`、`input_diff`、`diff`、`missing_sources`、`explain`、`apply_to` |
| 修正の優先順位 | `protect_sources:`、`prefer_retracting:`、`source_weights:`、`baseline:`、`validate:`、候補の `rank`、`sources`、`affected_ids`、`lost_types`、`lost_methods`、`violations` |
| 入力検証の規則 | `required`、`required_if`、`min_value`、`max_value`、`min_length`、`max_length`、`pattern`、`min_count`、`max_count`、`closed`、`registered`、`current_terms`、`allowed_terms` |
| 定義の検査 | `schema.unsatisfiable_concepts`、`explain_unsatisfiable`、`Onto.spec`、`Onto::SpecFailure` |
| 非所属の編集 | `assert_not_type!`、`retract_not_type!`、Record の `negative_types` |
| 出典 | `world.source`、`world.sources`、`snapshot.sources`、Record の `set!` と `fact_sources`、`Evidence#sources` |
| 証明・出典の監査 | `snapshot.proofs`、`facts_from`、`depends_on`、`essential_sources`、`without_source`、`world.retract_source!` |
| 差分 | `diff.changed_sources`、個体別の `changed_classifications`、`newly_refuted_types`、`no_longer_refuted_types`、`added_negative_types`、`removed_negative_types`、`changed_fact_sources`、`changed_evidence`、`changed_type_sources`、`changed_method_sources` |
| 入力差分 | `world.fact_diff(other)`、`Onto::FactDiff` の `changed_ids`、`[]`、`source_changes`、`registration_order`、`empty?`、`explain`、未設定を示す `Onto::FactDiff::UNSET` |
| 入力差分の適用・取り消し | `changes.apply_to(world, validate: nil, strict_methods: false)`、`changes.reverse`、`world.transaction(changes: changes)` |
| 入力差分の保存・復元 | `changes.save(path, compact: false)`、`schema.load_fact_diff(path, base: nil)`、JSON 形式 `onto/fact-diff/1` と軽量版 `onto/fact-diff/2` |
| 三方向マージ | `base.merge(local, remote, validate: nil, ensure_contract: nil, strict_methods: false)`、`success?`、`conflicts`、`conflict.selectable?`、`resolve`、`preview`、`violations`、`method_conflicts`、`changes`、`explain`、`apply_to(local)` |
| スキーマ | `Onto.define` とその定義ブロック内の DSL、概念の Module、`lookup`、`children_of`、`super_properties_of`、`property_chains`、`to_turtle` |
| 編集 | `schema.new_world`、`world.individual`、`world[id]`、プロパティの読み書き、`record.retract_value!`、型と相異性の明示・撤回、`assert_same!`、`retract_same!`、`assert_not!`、`retract_not!`、閉鎖・解除 |
| 検証付き編集 | `world.transaction`、`Onto::TransactionResult` の `committed?`、`stale?`、`input_diff`、`snapshot`、`violations`、`error`、`conflicts`、`method_conflicts` |
| 推論 | `world.reason`、`Onto::InconsistencyError`、`snapshot[id]`、`classify`、`classification`、`classify_value`、`asserted_types`、`inferred_types`、`all_types`、概念で定義したメソッド |
| 仮編集 | `world.what_if`、`snapshot.what_if`、`snapshot.to_world`、`Onto::Preview` の `before`、`after`（`snapshot`）、`diff`、`success?`、`issues`、`conflicts`、`explain` |
| メソッドの競合 | `method_providers`、`method_conflicts`、`check_method_conflicts!`、`world.reason(strict_methods: true)`、`Onto::MethodConflictError` |
| 検索・検証 | `instances_of`、`subjects`、`shortest_path`、`different?`、`same_as?`、`identity_pairs`、`Onto.profile`、`validate`、`to_shacl` |
| 根拠 | `evidence`、`value_evidence`、`relation_evidence`、`negative_evidence`、`identity_evidence`、`method_evidence`、`explain`、`explain_not`、`explain_method`、`to_mermaid`、`Evidence` の各フィールドと出力メソッド |
| 不整合 | `InconsistencyError#conflicts`、`SchemaPreview#conflicts`、`Onto::Conflict` の `subject`、`kind`、`message`、`evidence`、`to_text`、`to_mermaid`、`to_h` |
| 保存・移行 | `save`、`load_world`、`diff`、`with_term_replacements`、スキーマ比較と `preview` |
| 変更前後の契約 | `comparison.preview(snapshot, ensure_contract: contract)`、`before_contract_violations`、`contract_violations`、`contract.for_schema(new_schema)` |
| 交換 | `world.to_turtle`、`snapshot.to_turtle`、`facts_to_turtle`、`world_from_turtle`、`to_rdf_graph`、`sparql` |

## 互換性を確認するポイント

- 0.65 から 修正候補の試行では契約の違反箇所や根拠を優先し、分離可能な編集では差分推論を使います。探索上限内の候補や同順位の順序は従来と変わることがあります。

- 0.64 から `comparison.preview(snapshot, ensure_contract: contract)` は変更前後の契約違反を比較できます。`contract.for_schema` で同一名前空間の新定義に検査を移せます。

- 0.63 から `report.apply_to` と再確認後の `check.apply_to` は `confirmed_by:` で追加する事実ごとに確認元の出典を記録できます。

- 0.62 から `report.explain_failure` と `report.diagnostics` で、契約の不足、編集の除外理由、試行の失敗理由と停止条件を調べられます。

- 0.61 から `require_valid: true` を指定した修正探索では、契約と業務検証の両方を満たす案だけを採用します。既定の順位付けは従来どおりです。

- 0.60 から `world.repairs_for(contract)` は契約を満たす修正案を探索します。`add:` は追加を許可する型と値、`retract:` は撤回を許可する明示事実です。従来の `world.repairs` は引き続き不整合に対する撤回だけを探索します。

- 0.59 から `result.resolve { |conflict| ... }` で三方向マージの競合ごとに `:base`、`:local`、`:remote` を選び、nil なら保留できます。選択後も推論・契約・業務規則と厳格モードの検査を行います。

- 0.58 から `each_instance_of` で推論後の個体群を検査できます。`baseline:` を指定すると以前の対象の所属も保護します。

- 0.57 から `entails_value`、`refutes_value`、`unknown_value` でリテラルと推論された関係を `classify_value` と同じ三値で検査できます。

- 0.56 から `responds_to :order, :points, provided_by: :Reward` で実際に選ばれた実装の提供元を `Onto.contract` と `Onto.spec` から検査できます。

- 0.55 から `base.merge(local, remote)` で独立した明示事実の変更を統合し、競合と再推論結果を確認できます。成功した結果の `changes` は local を起点にした入力差分です。

- 0.54 から `changes.save(path, compact: true)` で変更した項目と前後の照合値を保存し、`schema.load_fact_diff(path, base: world)` で復元できます。既定の保存形式は従来どおりです。

- 0.53 から `Onto.contract(schema)` で型判定・公開メソッドの期待を定義し、`ensure_contract:` で取引、入力差分、修正候補の探索・再確認・適用を検査できます。

- 0.52 から `world.repairs` の `protect_types:` と `protect_methods:` で推論後の要件、`protect_facts:` で撤回を許さない明示事実を指定できます。再確認にも引き継ぎます。

- 0.51 から修正・証明探索・出典撤回に共通の `record.retract_value!` は、値を撤回した一覧の閉鎖も解除します。候補の `opened_properties` と、基準からの `added_types`、`added_methods` を確認できます。

- 0.50 から `Onto::FactDiff` を `save` で保存し、`schema.load_fact_diff` で復元できます。`onto/fact-diff/1` は変更前後の World の明示事実を収録し、既存の World 単体の保存形式を引き続き使えます。

- 0.49 から `world.fact_diff(other)` は比較時点の両方の明示事実を保持します。`changes.apply_to(world)` で適用し、`changes.reverse.apply_to(world)` で取り消せます。いずれも適用前に入力の一致を確認して再推論します。

- 0.48 から 同じスキーマの World の明示事実を `fact_diff` で比較できます。`recheck` の全結果と `stale?` が真の適用・編集結果には `input_diff` が入ります。

- 0.47 から `report.recheck(world, candidate)` で元の探索条件を使い、同じ撤回操作の組を再確認できます。適用には `check.apply_to(world)` を使います。

- 0.46 から `report.apply_to(world, candidate)` で候補を再検証して確定できます。探索後やトランザクション中に元の明示事実が変わった場合は `result.stale?` が真になり、編集用コピーは反映されません。

- 0.45 から `world.repairs` で出典の保護、優先順位、業務違反と正常時からの影響を指定できます。順位付け時は探索した候補を比較した後に `limit` を適用します。

- 0.44 から `world.transaction(validate: profile, strict_methods: true)` は編集用コピーを検証し、成功時だけ元の World の状態を差し替えます。成功後は `world[id]` を取り直してください。

- 0.43 から `facts_from`、`depends_on`、`without_source`、`essential_sources` で出典撤回の影響を調べられます。`world.retract_source!` は最後の出典を失った事実を撤回し、列挙値の欠落時は閉鎖も解除します。

- 0.42 から `snapshot.proofs(id, type, limit: 8, max_trials: 64)` で明示した前提の撤回により発見できる証明を探索します。`complete?` はこの探索を打ち切らなかったことだけを示します。

- 0.41 から 判定が同じでも選択された証明が変わると `diff.changed_ids` に含めます。`diff[id].changed_evidence`、`changed_type_sources`、`changed_method_sources` で内訳を確認できます。

- 0.40 から `Onto.fragment(:name) { ... }` で定義を分けられます。`Onto.define` の `fragments: [part]` または定義内の `import part` で合成し、`schema.fragments` で取り込んだ定義を確認できます。

- 0.39 から `world.reason(previous: snapshot)` が同じスキーマで差分推論を試みます。`incremental?` と `recomputed_ids` で型を再計算した範囲が分かります。省略時は従来の全件推論です。

- 0.38 から `world.repairs(max_changes: 1, limit: 10, max_trials: 100)` で撤回案を探索できます。結果の `candidates`、`conflicts`、`trials`、`truncated?` と、候補の `edits`、`snapshot`、`to_world`、`explain` を確認できます。

- 0.37 から `intersection_of`、`union_of`、`complement_of` に存在・全称・個数・値・データ範囲の制約を直接渡せます。匿名条件に Ruby の型は追加しません。

- 0.36 から 検証プロファイルで `max_value`、`min_length`、`max_length`、`pattern`、`min_count`、`max_count`、`required_if` を使えます。件数は明示した値を重複なしで数えます。

- 0.35 から `world.source(id, name:, url: nil)` で登録した出典を Record の `assert_type!`、`assert_not_type!`、`set!`、`assert_not!`、`close_property!` に `source:` で渡せます。`evidence.sources` は採用した証明中の出典 ID、`snapshot.sources` は登録情報です。出典の登録がある場合は JSON `onto/world/5` を使います。

- 0.34 から `Onto.spec(schema)` の各 `scenario` で `entails`、`refutes`、`unknown`、`responds_to` または `inconsistent` を検査できます。不一致は `Onto::SpecFailure`、成功時は `scenarios` と `assertions` を持つ結果を返します。

- 0.33 から `world.assert_not_type!(id, type)` と `retract_not_type!` で非所属を明示・撤回できます。Record では ID を省きます。`negative_types` は明示分だけです。JSON は非所属の明示がある場合に `onto/world/4`、Turtle は `owl:complementOf` への所属を使います。

- 0.32 から `schema.unsatisfiable_concepts` で所属不能と証明できた概念名を取得できます。`schema.explain_unsatisfiable(name)` は検出した理由を一つ返し、検出できない場合は `nil` を返します。

- 0.31 から `diff[id].changed_classifications` は共通の個体・概念で判定が変わった場合に `[変更前, 変更後]` を返す Hash です。`newly_refuted_types` と `no_longer_refuted_types` で非所属の変化を確認できます。

- 0.29 から `snapshot.method_providers(id, name)` で概念が提供する公開メソッドの探索順を確認できます。`method_conflicts(id)` は競合したメソッド名から概念名の配列への Hash、`method_conflicts` は競合のある個体 ID からその Hash への対応です。親子の上書きと自動生成された同じ読み取りメソッド同士は競合から除きます。
- 既定のメソッド選択順は変わりません。`reason(strict_methods: true)` では競合があると `Onto::MethodConflictError` を送出します。例外の `conflicts` は `snapshot.method_conflicts` と同じ形式です。`snapshot.method_evidence(id, name)` は選択された概念の根拠と、競合時には `:method_conflict` の前提を含みます。`diff[id].changed_method_conflicts` は選択された提供元が変わらない競合の増減も含みます。
- `world.what_if { |copy| ... }` と `snapshot.what_if { |copy| ... }` は編集用のコピーを渡して再推論し、`Onto::Preview` を返します。成功時の `after` と `snapshot` は同じ不変の結果です。再推論の失敗は `issues`、論理的不整合の詳細は `conflicts` で確認します。基準の推論と編集ブロックで発生した例外はそのまま伝わります。
- `snapshot.to_world` で明示した事実だけを独立して編集できます。保存形式の変更はありません。スキーマ変更の `Onto::SchemaPreview` も `Onto::Preview` の API を共有します。


- 0.28 から `property` に `reflexive:`、`irreflexive:`、`asymmetric:`、`disjoint_with:` を指定できます。スキーマの `disjoint_properties(*names)` で複数のプロパティを相互に排他にできます。変更の影響は `:reasoning` です。
- `world.assert_not!(id, prop, value)` で値を否定し、`world.retract_not!(id, prop, value)` で撤回します。Record からは最初の ID を省きます。個体に追加した `negative_assertions` はプロパティ名に使えません。明示した否定の差分は `diff[id].added_negatives` と `removed_negatives` に `[prop, value]` の配列として残ります。
- `snapshot.classify_value(id, prop, value)` は `:entailed`、`:refuted`、`:unknown` のいずれかを返します。`negative_evidence` は否定の根拠を返し、推論で得た辺との矛盾は `InconsistencyError#conflicts` の `:negative_property` で確認できます。
- 明示した否定を含む JSON は `onto/world/3` です。読み込みには 0.28 以上が必要です。否定の宣言がなければ従来どおり `/1` または `/2` で保存します。Turtle の事実の入出力では `owl:NegativePropertyAssertion` を使います。

- 0.27 から `property :registry, inverse_functional: true` で同じ対象を参照する個体の同一性を、概念内の `has_key :shop, :number` で各項目の値を共有する所属個体の同一性を推論できます。複数のキー宣言は独立して適用します。どちらもスキーマ差分では `:reasoning` です。既存の保存形式は変わりません。
- `identity_evidence` から `:inverse_functional` と `:has_key` の根拠をたどれます。`:has_key` の `subject` は概念名、`object` は項目名の配列です。前提には両者の所属と各項目の共通値の証拠が入ります。逆機能性から得た参照先の相異性の根拠は `:inverse_difference` です。
- 同一性の追加で別名の値も見えるため、`multiple: false` で複数の値が生じると `ArgumentError` になります。既存の明示した相異性との衝突は、適用前にスキーマ差分の `preview` で調べられます。

- 0.26 から `min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` に `some_values_from`、`all_values_from`、3 種の個数制約を指定できます。条件は参照先ごとに検査します。各段階のプロパティは個体参照専用です。内側の条件や経路の変更はスキーマ差分で `:reasoning` になります。
- 例として `min_cardinality(:cups, 2, is_a: some_values_from(:ingredients, is_a: :Coffee))` の根拠の `object` は `{ count: 2, is_a: [:some_values_from, :ingredients, :Coffee] }` です。`:qualified_value` の前提から参照と内側の証明をたどれます。
- 相異性と上限から導いた内側の制約への非所属の根拠は `:denied_restriction`、別名への伝播は `:same_denial` です。条件を満たすことと両立しなければ、不動点で `InconsistencyError#conflicts` に根拠が残ります。匿名の条件や推論した型を保存する必要はなく、保存形式は変わりません。

- 0.25 から `intersection_of(:A, :B, ...)`、`union_of`、`complement_of` を相互に入れ子にできます。`equivalent_to`、`sub_class_of`、オブジェクトプロパティの存在・全称・個数制約の `is_a:` で使えます。`all_values_from` の `not_a:` には引き続き概念名を指定します。
- 同じ演算の積集合同士、和集合同士は平坦化し、順序や重複を無視してスキーマを比較します。積集合の成立の根拠は `:intersection_of` で、`object` に各条件を並べます。例えば `intersection_of(:A, union_of(:B, :C))` なら `[:A, [:union_of, [:B, :C]]]` です。積集合から導く名前付きの所属は `:intersection_member`、他の条件の成立から最後の項を除外する根拠は `:intersection_branch_excluded` です。
- 参照先に課された匿名式も同一個体の別名に伝わります。矛盾は `InconsistencyError#conflicts` から調べられます。匿名式自体は個体の型一覧や保存する事実には含みません。保存形式は変わりません。

- 0.24 から `world.reason` が送出する `Onto::InconsistencyError` の `conflicts` は、不変の `Onto::Conflict` を格納した凍結配列です。`error.message` は `error.conflicts.map(&:message).join("\n")` と同じです。従来どおり不整合時は Snapshot を返しません。保存形式は変わりません。
- `subject` は検査対象の ID です。種類は `:identity`（同一性と相異性）、`:closure`（閉鎖）、`:disjoint`（排他）、`:exclusion`（所属と非所属）、`:requirement`（必要条件）です。同一性を検査する組では片方を `subject` とし、もう片方も根拠に含めます。一つの原因が複数の検査に現れる場合があります。
- `conflict.evidence` の根は `:conflict`、述語は矛盾の種類、目的語は説明文です。組み込み公理の `:requirement` では前提に条件と反例が並び、条件の述語は `:equivalent_to`、`:sub_class_of`、`:nested` のいずれかです。`contradictions` で文字列だけを返す拡張公理では、所属の根拠と `:reason` を記録します。
- `preview.issues` と `preview.explain` は従来の形式を維持します。`preview.conflicts` は再推論で論理的不整合を検出した場合に限り内容を持ちます。入力形式の誤りや `multiple: false` による投影時の `ArgumentError` は含みません。

- 0.23 から `snapshot.classify(obj, name)` は所属を `:entailed`、非所属を `:refuted`、未確定を `:unknown` で返します。`snapshot.classification(obj, name)` は `status` と `evidence` を持つ不変の `Onto::Snapshot::Classification` を返します。第 1 引数は ID または個体、第 2 引数は概念名の Symbol です。未登録の ID や未定義の概念を直接問い合わせると `KeyError` になります。
- **根拠の互換性**　0.22 まで非所属と未確定の両方に使っていた `evidence.kind == :unproven` は未確定だけを表します。非所属の根は `:refuted`、述語は `:not_a` です。従来の「所属していないか未確定」という判定には `classify(obj, name) != :entailed` を使えます。
- 必要条件に対する既知の反例を `:requirement_excluded` として伝播します。補集合、和集合の候補の絞り込み、相異性の判定などを経由して、既存のデータでも型やメソッドが増える場合があります。推論した非所属は保存せず、再推論で計算します。保存形式は変わりません。
- 0.22 からオブジェクトプロパティの `some_values_from` と `all_values_from` の `is_a:` に `min_cardinality`、`max_cardinality`、`exact_cardinality` を指定できます。個数制約の対象は全値、または概念名、和集合、補集合で指定した値です。内側の式は根拠の `object` に、例えば `[:exact_cardinality, :contents, 2, :Drink]` として保持します。条件の変更はスキーマ差分で `:reasoning` になります。保存形式は変わりません。
- 参照先に課された個数制約は `:nested_count`、同一個体から引き継いだ制約は `:same_count`、反例は `:impossible_count` です。特定の候補を選ばず、候補間の増分から厳密個数を満たす参照先の存在を導いた場合は `:exact_witness`、その途中の比較は `:count_step` です。
- 既存の個数制約でも、正の下限が保証されていれば値の ID が不明でもプロパティに指定した `domain` から主語の型を推論します。上限だけでは存在を導きません。型指定のない下限でも、閉鎖した候補数が必要数と同じなら候補同士の相異性を導きます。これにより型やメソッドが増えたり、同一性との矛盾が検出されたりする場合があります。
- 0.21 からオブジェクトプロパティの `some_values_from` と `all_values_from` の `is_a:` に、`all_values_from` を指定できます。内側の条件は根拠の `object` に `[:all_values_from, :ingredients, :Plant]` や `[:all_values_from_not, :ingredients, :Dairy]` として保持します。`not_a: :Dairy` と `is_a: complement_of(:Dairy)` は同一の定義です。
- 参照先に課された全称条件は `:nested_all`、同一個体から引き継いだ条件は `:same_all`、全称条件への反例は `:impossible_all`、閉鎖された全候補に共通する参照は `:common_value` です。JSON の保存形式は変わりません。
- 既存の定義でも、既知の型が同じかより強い全称制約を保証していれば、未閉鎖の個体に型やメソッドが追加される場合があります。上位プロパティへの全称制約は下位にも適用します。逆方向には適用しません。全称制約だけから値の存在やプロパティの `domain` は導きません。
- 0.20 からオブジェクトプロパティの `some_values_from` と `all_values_from` の `is_a:` に、さらに `some_values_from` を指定できます。根拠の `object` は、例えば `[:some_values_from, :beans, :LocalBean]` です。経路や末端条件の変更はスキーマ差分で `:reasoning` になります。
- 参照先に課された存在条件の根拠は `:nested_some`、同一個体から引き継いだ根拠は `:same_some`、存在できない根拠は `:impossible_some` です。存在条件は匿名のまま保持し、個体 ID や参照を補いません。保存形式は変わりません。
- 既存のオブジェクトプロパティでも、`some_values_from` が所属する型の必要条件なら、値の ID が未確定でもそのプロパティに明示した `domain` が主語の型に加わります。従来より型やメソッドが増える場合や、排他的な型との矛盾が検出される場合があります。
- 0.19 から `min_cardinality`、`max_cardinality`、`exact_cardinality` の `is_a:` に `union_of(:Coffee, :Tea)` と `complement_of(:Sweet)` を指定できます。対象はオブジェクトプロパティです。スキーマ比較では候補の順序や重複を無視し、条件の変更を `:reasoning` として報告します。保存形式は変わりません。
- 個数制約の根拠の `is_a` は和集合なら `[:union_of, [:Coffee, :Tea]]`、補集合なら `[:complement_of, :Sweet]` です。必要数から導く和集合と非所属は `:count_union`、`:count_exclusion`、上限から導く所属と非所属は `:limit_member`、`:limit_exclusion` です。名前付き概念の個数上限からの非所属にも、従来の `:excluded` に代わり `:limit_exclusion` を使います。
- 0.18 からオブジェクトプロパティの `some_values_from` と `all_values_from` の `is_a:` に `union_of(:A, :B)` や `complement_of(:A)` を指定できます。全称制約での `is_a: complement_of(:A)` と `not_a: :A` はスキーマ比較でも同一です。
- 閉鎖済みの候補が一つに絞られると、既存の名前付き概念を使った存在制約からも参照先の型が増えることがあります。匿名の和集合は `all_types` に追加されません。和集合の根拠は `:universal_union`、`:required_union`、存在条件から確定した非所属の根拠は `:required_exclusion` です。JSON の保存形式は変わりません。
- 0.17 から `union_of(:A, :B, ...)` と `complement_of(:A)` を `equivalent_to` と `sub_class_of` の両方で使えます。引数は名前付き概念の Symbol です。和集合には異なる概念が 2 個以上必要です。順序や重複だけの変更はスキーマ差分になりません。候補の変更は `:reasoning` です。
- 和集合と補集合の判定根拠は `:union_of` と `:complement_of` です。候補の絞り込みによる所属には `:union_member`、共通の祖先には `:union_ancestor`、補集合の否定からの所属には `:double_negation` を使います。`snapshot.disjoint_from?(id, type)` が真なら非所属を証明できています。JSON の保存形式は変わりません。
- 0.16 から `data_some_values_from` と `data_all_values_from` を `equivalent_to` と `sub_class_of` の両方で使えます。整数には `gt:`、`gte:`、`lt:`、`lte:`、文字列には `min_length:`、`max_length:` または単独の `length:` を指定します。境界は整数です。空の範囲や型に合わない条件は定義時に `ArgumentError` になります。
- 範囲条件の根拠は `:data_some_values_from` と `:data_all_values_from` で、`Evidence#object` は境界を表す凍結済みの Hash です。範囲から一意に導いた値の根拠は `:range_value` です。スキーマ比較では整数の `lt: 500` と `lte: 499` を同じ範囲として扱い、範囲の変更は `:reasoning` として報告します。JSON の保存形式に変更はありません。
- 0.15 から `min_cardinality`、`max_cardinality`、`exact_cardinality` に `is_a: :Drink` のように対象の概念を指定できます。`sub_class_of` と `equivalent_to` の両方で使えます。型の指定を変えたときのスキーマ差分は `:reasoning` です。JSON の保存形式に変更はありません。
- 個数制約の `Evidence#object` は名前付き概念の指定時に `{ count: 2, is_a: :Drink }` の形で、指定を省略すると従来どおり整数です。個数から導いた型・同一性・相異性は `evidence`、`identity_evidence`、`difference_evidence` で確認できます。
- 0.14 から `world.assert_same!(a, b)` と `world.retract_same!(a, b)` で個体の同一性を明示・撤回できます。`world.asserted_identity_pairs` と `snapshot.asserted_identity_pairs` は直接の宣言を返し、`diff` の `added_asserted_identity_pairs` と `removed_asserted_identity_pairs` は宣言の変更を返します。同一性の宣言を含む JSON は `onto/world/2` 形式になり、読み込みには 0.14 以上が必要です。Turtle の事実の入出力では `owl:sameAs` を使用します。
- 0.13 では `max_cardinality`、`exact_cardinality`、`functional: true` を追加しました。既存の閉鎖でも候補が一つに確定すれば別名の同一性を推論します。型・値・メソッドが増えたり、相異性や排他性との矛盾が判明したりすることがあります。複数の ID を返し得る参照では `multiple: false` の指定を確認してください。
- `snapshot.same_as?(a, b)` は同一性を証明できたときに真を返します。`identity_evidence(a, b)` はその根拠または `nil`、`identity_pairs` は異なる ID 間の証明済みの組を Set で返します。`diff` で `added_identity_pairs` と `removed_identity_pairs` を確認できます。
- 0.12 からオブジェクトプロパティに `sub_property_of`、`symmetric: true`、`property_chain` を指定できます。`relation_evidence` の根拠に `:sub_property`、`:symmetric`、`:property_chain` が加わります。連鎖の `premises` は始点から終点までの順です。これらの規則の変更はスキーマ差分で `:reasoning` に分類します。
- 0.11 から `sub_class_of` に制約を渡して必要条件を指定できます。既存の `equivalent_to has_value(...)` も、型に所属していれば値を導出します。特に明示型を与えているデータでは、追加の値や型、閉鎖との矛盾、`multiple: false` の複数値エラーを確認してください。編集データの形式は変わりません。
- `snapshot.value_evidence(id, prop, value)` は正規化済みの値（参照・語彙は Symbol、リテラルはその値）の根拠を返し、値がなければ `nil` を返します。`has_value` で追加した値の根拠は `:required_value` です。
- 0.10 では `all_values_from(:items, is_a: :Book)` を追加しました。既知の参照先に必要な型を付けた根拠は `:universal_type`、閉鎖された全要素の所属を確認した根拠は `:all_values_from` です。`not_a:` を指定した既存の定義も引き続き使えます。
- 編集中の参照は Symbol です。スナップショットでは登録済みの参照を同じスナップショットの個体に解決します。再推論後も以前の型・メソッド・値は保持されます。
- 保存と Turtle 出力は明示した事実を使います。推論の修正で同じ入力に対する型やメソッドが増減することがあります。更新時は代表的な入力で分類と業務上の検証結果を確認してください。
- 説明文と図は人が読むためのものです。プログラムで根拠をたどる場合は `Evidence#kind`、`subject`、`predicate`、`object`、`premises` を使います。根拠の種類は追加されることがあります。複数の証明がある場合の選択順は保証しません。
- 全称制約から得た非所属には `:excluded` または `:excluded_subclass` の前提が付きます。単に型が付いていないだけでは非所属とはいえません。

推論器の内部クラス、依存関係の索引、各公理の内部メソッド、保存ファイルの内部表現は変更することがあります。推論は README に記載した規則の範囲に限られます。
