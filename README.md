# Pokemon Champions Team Builder - data collector

## タイプ相性表を隣接行列へ変換

計算用の相性表は、攻撃タイプを行、防御タイプを列とする18×18の行列へ変換できます。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/convert_type_chart_to_matrix.ps1
```

出力先は `data/pokemon_type_matchup_matrix_ja.json` です。タイプ名から添字を得るには
`type_index` を使い、値は `matrix[攻撃タイプの添字][防御タイプの添字]` で参照します。
複合タイプへの倍率は、同じ攻撃タイプに対する2つの防御タイプの値を掛け合わせます。

## 2匹の耐性補完ランキング

特性込みの防御プロファイルから、全ペアおよびポケモン別の補完ランキングを生成します。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_pair_complementarity_rankings.ps1
```

結果は `data/pokemon_pair_complementarity_all.json` と
`data/pokemon_pair_complementarity_by_pokemon.json` に保存されます。両ファイルの項目は
`pair_id` で対応します。全体ファイルは採用された特性とタイプ別の防御指標を持ち、
ポケモン別ファイルは高速な一覧取得用に相手、順位、主要指標を持つ索引です。

## ランキングUI

ブラウザ用の軽量データを生成してから、プロジェクトルートをローカルHTTPサーバーで公開し、
`index.html` を開きます。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_ui_data.ps1
powershell -ExecutionPolicy Bypass -File scripts/serve_ui.ps1
```

画面では全体ランキング、ポケモン別ランキング、名前検索、共通弱点数による絞り込みを利用できます。

### GitHub Pagesへの公開

`.github/workflows/pages.yml` が、`master` または `main` ブランチへのpush時に静的サイトだけを
GitHub Pagesへ配置します。リポジトリの **Settings → Pages → Build and deployment** で
Sourceを **GitHub Actions** に設定してください。以後はpushごとに自動更新されます。

まだGitHubリポジトリがない場合は、GitHub CLIへログインしてから次の1コマンドで、
初回コミット、公開リポジトリ作成、push、Pages有効化まで実行できます。

```powershell
gh auth login -h github.com -w
powershell -ExecutionPolicy Bypass -File scripts/deploy_github_pages.ps1
```

既定のリポジトリ名は `PokemonChampionsTeamBuilder`、公開範囲は `public` です。
変更する場合は `-Repository` または `-Visibility` を指定してください。

`top200_pokemon_list.txt`を基準に、順位・タイプ・種族値・採用率上位10技を
JSONへまとめるための一度限りの収集スクリプトです。

## 実行前の確認

バトルデータベース チャンピオンズは上位構築JSONのプログラム取得を認めていますが、
ランキング・個別ページのHTMLスクレイピングまで明示的に許可しているとは確認できません。
運営へ用途、対象約201ページ、同時接続1、10秒以上の間隔、一度限りであることを伝え、
許可を得てから実行してください。

## セットアップと実行

```powershell
python -m pip install -r requirements.txt
python scrape_pokemon_data.py `
  --acknowledge-permission `
  --user-agent "PokemonChampionsTeamBuilder/0.1 (contact: your-email@example.com)"
```

標準ではシーズン3（M-3）のシングルを10秒＋最大1.5秒のランダム間隔で取得します。
HTMLは`.cache/pokedb/`へ保存され、中断後も取得済みページには再アクセスしません。
JSONは1匹ごとに`top200_pokemon_data.json`へ保存されます。
