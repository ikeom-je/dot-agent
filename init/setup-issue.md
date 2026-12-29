dot-agent のセットアップを完了する。

- マージ先ブランチ `{{base}}`
- ハーネス {{harness}}
- 追加モジュール {{modules}}

- [ ] AGENTS.md の「プロジェクト固有」に技術スタックと正式グリーン判定に使うテストコマンドを書く。
- [ ] `.env.example` に必要な環境変数の名前と公開できるデフォルト値を書く。
- [ ] 方針が AGENTS.md に収まらなければ、`docs/design/templates/steering/` から必要なファイルだけを `docs/steering/` にコピーして埋め、AGENTS.md の「プロジェクト固有」からリンクする(不要なら省く)。
- [ ] マージ先ブランチの保護設定を確認する。`dev` を使う場合は必要に応じて作成し、保護する。
- [ ] 正式グリーン判定のコマンドを実行する CI のひな形を追加する。
- [ ] `git config core.hooksPath .githooks` でコミット・push 時の秘密情報の検査を有効にする(別の hook を使っていれば、そこから `.githooks/` の hook を呼ぶ)。
- [ ] Codex を使うなら、プロジェクトを信頼し `.codex/hooks.json` の hook を承認する。
- [ ] `.dot-agent.new` があれば本体に必要な変更を取り込んでから削除する。
- [ ] 各ハーネスの個人設定と auto モードの設定を確認する。
