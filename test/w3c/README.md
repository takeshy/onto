# W3C OWL 2 の回帰テスト

[OWL 2 Conformance 第3節](https://www.w3.org/TR/owl2-test/#Test_Cases) に基づき、[W3C のアーカイブ](https://www.w3.org/2009/11/owl-test/approved/semantics-direct.rdf) のうち `Approved` かつ `DIRECT` のテストから、前提と結論を Onto で検査できるものを選んでいます。対象は [manifest.rb](manifest.rb) に明記した 98 件です。未選択のケースについては合否を判定しません。

| 検査する内容 | 件数 | Onto での扱い |
| --- | ---: | --- |
| 排他的なクラスへの所属・非所属 | 6 | 多項の排他性を全ペアの排他性に展開し、補集合への所属は `disjoint_from?` で証明 |
| 和集合と補集合 | 4 | 枝からの所属と部分クラスの含意、排他的和集合からの候補の絞り込み、補集合との衝突を検査 |
| 積集合 | 3 | 全条件からの所属、所属から各条件への逆向き推論、各条件への部分クラスの含意を検査 |
| 対称・推移・逆関係 | 4 | `symmetric: true`、`transitive: true`、`inverse_of` で導かれる辺を検査 |
| 反射・非反射・非対称 | 6 | 自己参照の含意、非反射性と自己参照の衝突、逆向きの辺や対称性との衝突 |
| プロパティの排他性 | 7 | 個体参照と文字列について、二つ以上の排他なプロパティから相異性を導出し、同じ辺を共有する場合の不整合を検査 |
| 否定表明 | 4 | 個体参照・整数・文字列の肯定との衝突を検査 |
| プロパティ階層 | 4 | 上位への直接・間接の包含と、下位の辺に対する domain・range の適用を検査 |
| オブジェクトプロパティの同値性 | 10 | 前提の `owl:equivalentProperty` を双方向の `sub_property_of` に展開し、結論の同値性は両方向に新しい辺を与えて検査。排他性との衝突も含む |
| プロパティ連鎖 | 5 | 経路から得られる辺と推移性の含意・非含意を検査 |
| domain・range・継承 | 6 | 型と祖先を検査。上位クラスへの domain・range の含意は、新しい主語と目的語を持つ任意の辺で検査 |
| 値制約・存在制約 | 3 | 名前を持つ制約を `equivalent_to` で表し、主語の型と `has_value` から導出した参照を検査 |
| 入れ子の存在制約 | 2 | 逆関係、補集合、存在制約を組み合わせた前提の整合性を検査 |
| 全称制約 | 3 | 参照先の型の含意 2 件と、参照先の存在を含意しない 1 件を検査 |
| 整数の範囲制約 | 2 | 必要な値の範囲と全称制約の衝突を検査 |
| 相異性 | 2 | `different?` で対称性と排他的な型に基づく相異性を検査 |
| 同一性 | 6 | 反射性・対称性・推移性と、`differentFrom` または `AllDifferent` との衝突を検査 |
| キー・逆機能性 | 9 | キーの適用範囲、多値、複合キー、逆機能性による同一性・相異性、明示した相異性との衝突を検査 |
| 個数制約・機能性 | 8 | `functional`・上限 1 による同一性、上限 0・2 の違反、厳密個数と上下限の相互含意を検査 |
| 型を指定した個数制約 | 4 | 型と相異性による下限、上限から導く非所属と同一性、上限 0 の違反を検査 |

[抽出処理](../../script/extract_w3c.rb) は整数の 2 件を除いて RDF/XML の前提と結論を読み、IRI をケース内で一意なローカル名に短縮します。元の識別子と作成者は [cases.json](cases.json) に収録しています。クラス名には Ruby の定数名にするため接頭辞を付けます。テスト用の変換処理は gem に含まれません。

[実行時](../w3c_test.rb) は前提だけで World を作ります。含意テストでは推論に成功し、結論の全項目が成立する必要があります。不整合テストでは `world.reason` からの `Onto::InconsistencyError` だけを成功とします。テスト用の抽出処理では `owl:AllDifferent` の `owl:members` と `owl:distinctMembers` を各ペアの相異性に展開します。`owl:AllDisjointProperties` は各ペアの `owl:propertyDisjointWith` に展開します。`rdfbased-sem-npa-*` の 2 件は型宣言を省いた否定表明を三つの述語から復元します。製品の Turtle 読み込みは `facts_to_turtle` が出力する型宣言付きの否定表明に対応します。プロパティ名の置換やプロファイル判定は扱いません。

### キーと逆機能性

`New-Feature-Keys-001` と `002` の `owl:Thing` は前提に登場する全名前付き個体を含むテスト用の概念で表します。`003` と `004` では同名でも対象の型への所属が分からない個体との同一性は未確定です。`005` では 1 個体がキーに複数の値を持てることを確認します。`rdfbased-sem-key-def` は個体参照と文字列の複合キーです。

`WebOnt-InverseFunctionalProperty-001` は同じ参照先から始点の同一性を、`owl2-rl-rules-ifp-differentFrom` は始点の相異性から参照先の相異性を検査します。

### 入れ子の存在制約

`WebOnt-description-logic-024` と `025` は整合性テストです。匿名個体にテスト内だけの ID `:witness` を付け、`Satisfiable` の定義を `a` の補集合、`invF` で `a` に至る存在制約、`invR` から `invF` を経て `a` に至る存在制約の積として表します。024 の全個体に対する `f` の上限 1 は、025 と同じ機能性として扱います。

前提から推論が完了し、`a` への非所属が分かり、具体的な `invR` の参照が作られないことを確認します。これとは別に、同じスキーマで具体的な経路を与えて `Satisfiable` を導出する回帰テストも実行します。

### 積集合・和集合・補集合

`rdfbased-sem-bool-intersection-inst-comp` は両方の型から積集合への所属を、`rdfbased-sem-bool-intersection-inst-expr` は積集合から両方の型への所属を検査します。`rdfbased-sem-bool-intersection-term` では積集合に属する新しい個体を使い、各項への部分クラスの含意を検査します。

`rdfbased-sem-bool-union-inst-comp` は枝から和集合への所属を検査します。`rdfbased-sem-bool-union-term` で結論に現れる部分クラス関係は、各枝に属する新しい個体を作って上位の型が付くか調べます。`rdfbased-sem-bool-complement-inst` ではある型とその補集合への同時所属が不整合になることを確認します。

`New-Feature-DisjointUnion-001` の `owl:disjointUnionOf` は和集合の同値定義と候補間の排他性に展開します。匿名の補集合への所属は、同じ補集合を定義とする補助概念に所属させて表現します。Child に属し Girl に属さない Stewie が Boy に属することを検査します。

### 整数の範囲制約

`Contradicting datatype Restrictions` と `datatype-restriction-min-max-inconsistency` は Functional Syntax の前提を使います。この 2 件に必要な宣言、型の表明と `SubClassOf` の整数制約だけを読み、未対応の式があれば抽出を中止します。`DataOneOf` は連続する整数 2 個に限り、同じ値集合を表す閉区間に変換します。

### 個数制約と同一性

`New-Feature-ObjectQCR-001` は結論の `owl:onClass` と `owl:minQualifiedCardinality` を使って指定した個体の下限を判定します。`002` は上限 1 に達した状態で、既知の対象とは異なる個体が対象の型に属さないことを検査します。`rdfbased-sem-restrict-maxqcr-inst-obj-one` と `zero` は名前付きの制約を `equivalent_to` として表現します。

`WebOnt-cardinality-001` から `004` では、前提のクラスに属する新しい個体を登録し、結論の各制約を判定します。匿名の積集合でまとめた必要条件は各要素に展開します。`WebOnt-maxCardinality-001` の個体に直接課された上限は、その個体だけに付けた補助概念の必要条件として扱います。同一性の含意は `same_as?` で検査します。

### プロパティ連鎖と推移性

推移性を結論に持つケースでは、新しい 3 個体を `p` で順に結び、始点から終点への `p` が導けるかを調べます。`p` を 2 回たどって `p` を導く連鎖では成立します。`New-Feature-ObjectPropertyChain-BJP-004` では `p` の次に `q` が必要なため、`p` を 2 回たどるだけで推移性を認めてしまう実装を検出できます。

### 全称制約の含意と非含意

`WebOnt-allValuesFrom-001` と `002` の前提は、クラス R の必要条件として「p の値はすべて C」と指定します。`sub_class_of all_values_from(:p, is_a: :C)` で表し、全称条件だけから R への所属を導くことを防ぎます。

`001` では既知の参照先が C に属することを確認します。`002` の非含意テストでは、結論中の空白ノードを「C に属する p の値が少なくとも一つ存在する」と解釈します。元の前提で存在が未確定であること、空の閉鎖を加えても整合すること、参照先を実際に追加すると存在条件が成立することを順に検査します。

## 元データとの照合

リポジトリのルートで `bundle install` 後に実行します。取得するのは 2009 年 11 月版の RDF/XML です。抽出前に [manifest.rb](manifest.rb) の SHA-256 と照合します。

```sh
curl -fsSL https://www.w3.org/2009/11/owl-test/approved/semantics-direct.rdf -o approved-direct.rdf
bundle exec ruby script/extract_w3c.rb approved-direct.rdf --check
bundle exec rake w3c
```

`--check` は収録データに差があると失敗します。ケースを追加するときは識別子と必要な変換規則を追加し、`--check` を外して再生成します。前提と結論の両方が元の公理を保っていることを差分で確認してください。
