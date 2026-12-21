# intent: init-script

プロファイル: standard
規模: 標準(新しい公開インターフェース init.sh)
Issue: #52

- 解きたい課題: dot-agent をほかのプロジェクトへ入れるとき、何をコピーし、どのハーネスの設定が要るかが分からず、導入後の更新もできない
- この bolt でやること: init/manifest.txt・init/gitignore・init/insights.md・init/setup-issue.md・init.sh・tools/test-init.sh。
  AGENTS.md と文書のオプション行に印を付け、リンク切れと main 前提をなくす。link-agents.sh を Claude 用ファイルが無いとき入口を作らないようにする
- やらないこと: git hook による sanitize(別 issue)/ ブラインドレビュー手順(別 issue)/ 対話式の選択画面
- 完了の定義: spec.md の受け入れ条件をすべて tools/test-init.sh で確かめ、正式グリーン判定と tools/test-*.sh が通る
