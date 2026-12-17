# W3C OWL 2 の回帰テスト

[OWL 2 Conformance 第3節](https://www.w3.org/TR/owl2-test/#Test_Cases) に基づき、[W3C のアーカイブ](https://www.w3.org/2009/11/owl-test/approved/semantics-direct.rdf) のうち `Approved` かつ `DIRECT` のテストから、前提と結論を Onto で検査できるものを選んでいます。対象は [manifest.rb](manifest.rb) に明記した 18 件です。未選択のケースについては合否を判定しません。

| 検査する内容 | 件数 | Onto での扱い |
| --- | ---: | --- |
| 排他的なクラスへの所属・非所属 | 5 | 多項の排他性を全ペアの排他性に展開し、補集合への所属は `disjoint_from?` で証明 |
| 対称・推移・逆関係 | 3 | 対称性は自分自身を逆プロパティに指定し、推論された辺を検査 |
| domain・range・継承 | 6 | 型と祖先を検査。上位クラスへの domain・range の含意は、新しい主語と目的語を持つ任意の辺で検査 |
| 値制約・存在制約 | 2 | 名前を持つ制約を `equivalent_to` で表し、主語の型を検査 |
| 相異性 | 2 | `different?` で対称性と排他的な型に基づく相異性を検査 |

[抽出処理](../../script/extract_w3c.rb) は RDF/XML の前提と結論を読み、IRI をケース内で一意なローカル名に短縮します。元の識別子と作成者は [cases.json](cases.json) に収録しています。クラス名には Ruby の定数名にするため接頭辞を付けます。テスト用の変換処理は gem に含まれません。

[実行時](../w3c_test.rb) は前提だけで World を作ります。含意テストでは推論に成功し、結論の全項目が成立する必要があります。不整合テストでは `world.reason` からの `Onto::InconsistencyError` だけを成功とします。補集合への所属を含意するテストと、ある結論が含意されないことを検査する Negative Entailment は区別しています。後者、プロファイル判定、構文変換、個体の同一性の統合などは今回の対象外です。

## 元データとの照合

リポジトリのルートで `bundle install` 後に実行します。取得するのは 2009 年 11 月版の RDF/XML です。抽出前に [manifest.rb](manifest.rb) の SHA-256 と照合します。

```sh
curl -fsSL https://www.w3.org/2009/11/owl-test/approved/semantics-direct.rdf -o approved-direct.rdf
bundle exec ruby script/extract_w3c.rb approved-direct.rdf --check
bundle exec rake w3c
```

`--check` は収録データに差があると失敗します。ケースを追加するときは識別子と必要な変換規則を追加し、`--check` を外して再生成します。前提と結論の両方が元の公理を保っていることを差分で確認してください。
