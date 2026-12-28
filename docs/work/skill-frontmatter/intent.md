# intent: skill-frontmatter
プロファイル: standard / 規模: 軽量修正(検査1つとテスト・文書2行。spec は intent で兼ねる) / Issue: #16
- 課題: #16 の配置(正本 .agents/skills + .claude/skills のリンク)とリンク検査は済んでいるが、完了の定義にある frontmatter の検査と、シンボリックリンクを作れない環境での手順が無い
- やること: link-agents.sh check/sync で、スキルとエージェント定義の frontmatter(name が名前と同じ・description が空でない)を検査する。cli-routing の互換性の節に frontmatter とシンボリックリンクを作れない環境の手順を書く
- やらないこと: 別スクリプト(check-skills.sh)を新設すること(link-agents.sh がすでに正本とリンクの検査を担っているので、そこに足す)/ YAML の完全な解析
- 完了の定義: 壊れた frontmatter を check が報告するテストが通り、正式グリーン判定と tools/test-*.sh が通る
