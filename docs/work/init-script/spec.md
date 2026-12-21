# spec: init-script

## 使い方

```
<dot-agent>/init.sh <対象ディレクトリ> [--with <モジュール,...>] [--harness <claude,codex,agy>]
                    [--base <ブランチ>] [--issue] [--dry-run] [--update]
```

- `--with`: 追加するモジュール(今は `product` だけ)。既定は無し(最小構成)。
- `--harness`: 入れるハーネスの設定。既定は `claude,codex,agy`。`other` は常に入る。
- `--base`: マージ先ブランチ。省略時は対象に `dev` ブランチ(ローカルか origin)があれば `dev`、無ければ `main`。
- `--issue`: 導入後に対象リポジトリで `gh issue create` を実行し、セットアップ issue を作る(本文は `init/setup-issue.md`)。
- `--dry-run`: 行うことを表示するだけで、何も変えない。
- `--update`: 前回の導入記録に従って更新する(下記)。`--with`・`--harness`・`--base` を省くと記録の値を使う。
- 終了コード: 0 成功 / 1 対象が git リポジトリでない・引数の誤り・その他の失敗 / 2 内容が違うファイルがあり `.dot-agent.new` を置いた
  (処理は最後まで行う)。

## 何を入れるか(R1)

- `init/manifest.txt` の各行は `<グループ>\t<パス>`。グループは `core` / `product` / `harness:claude` / `harness:codex` /
  `harness:agy`。パスは dot-agent のルートからの相対で、ファイルかディレクトリ(ディレクトリは中のファイルをすべて)。
  `#` で始まる行と空行は無視する。
- core: AGENTS.md・.env.example・.gitignore・.agents/{denylist.txt,sensitive-allow.txt,allowlist.example.txt,
  sensitive-terms.example.txt}・.agents/harness/other.md・.agents/skills/{bolt,cli-routing,cross-review,sanitize,
  roster-review,skill-install}・.agents/agents/cross-reviewer.md・docs/process/*.md・docs/work/README.md・
  docs/design/templates/・docs/knowledge/README.md・tools/{new-bolt,scan-sensitive,search-knowledge,link-agents,guard-bash,
  dir-access}.sh
- product: .agents/skills/{prfaq,ux-research,user-story,ux-design}・.agents/agents/ux-researcher.md・docs/product/templates/
- harness:claude: .agents/harness/claude-code.md・.claude/settings.json(CLAUDE.md は link-agents.sh sync が作る)
- harness:codex: .agents/harness/codex.md・.codex/config.toml・.agents/agents/codex-worker.md
- harness:agy: .agents/harness/antigravity.md・.gemini/settings.json(GEMINI.md は link-agents.sh sync が作る)
- 入れないもの: README.md・tools/test-*.sh・tools/check-links.sh・docs/knowledge/insights.md の中身・.claude/settings.local.json・
  .claude/output-styles/・個人ファイル(.agents/allowlist.txt など)・.env。insights.md は見出しだけのひな形を作る。

## 書き方(R2)

- 対象に無いファイルはコピーする。同じ内容ならそのまま。違う内容なら上書きせず `<パス>.dot-agent.new` を置き、最後に一覧を出す。
- `.gitignore` は例外で、対象に無い行だけを末尾に足す(`.new` は作らない)。
- 実行権限はコピー元に合わせる。
- 対象の外・`.git/`・`.env` には書かない。シンボリックリンクを辿って対象の外へ書かない。

## 中身の調整(R3)

- `<!-- option:<モジュール> -->` を含む行は、そのモジュールを選んでいなければ消してコピーする。
  `<!-- harness:<名前> -->` を含む行は、そのハーネスを選んでいなければ消す。印のコメント自体はどちらでも残さない。
  (dot-agent 側の AGENTS.md・docs のオプションやハーネスに関する行に印を付ける)
- AGENTS.md の「## プロジェクト固有」節は、dot-agent 自身の内容を除き、記入例のコメントと
  `- マージ先ブランチ: \`<base>\`` の1行に置き換える。
- これらの調整をした後の内容で、R2 の「同じ内容」を判定する。

## 導入記録と更新(R4)

- `.agents/dot-agent.json` に `{"source": "<dot-agent の git コミット>", "modules": [...], "harness": [...], "base": "<base>",
  "files": {"<パス>": "<書いた内容の sha256>"}}` を書く(jq で生成)。`.new` を置いたファイルは記録しない。
- `--update`: 記録の `files` にあり、対象の今の内容のハッシュが記録と同じ(手を入れていない)ファイルは新しい内容で上書きする。
  違えば `.new` を置く。記録に無いファイルは R2 どおり。
- 2回続けて同じ引数で実行しても、2回目は何も変えず終了コード 0。

## 仕上げ(R5)

- 対象で `LINK_AGENTS_ROOT=<対象> <対象>/tools/link-agents.sh sync` を実行して入口とリンクを作る。
- 最後に、入れたもの・置いた `.new`・次にやること(セットアップ issue を進める)を表示する。

## テスト(R6)— tools/test-init.sh(一時ディレクトリに git リポジトリを作って実行)

- 最小構成: core とハーネス3つが入り、product のスキルは無い。AGENTS.md に option:product の行が無く、印のコメントも無い。
  CLAUDE.md・GEMINI.md ができ、対象で `tools/link-agents.sh check` が 0。.env・README.md・tools/test-*.sh は無い
- `--with product`: product のスキルとテンプレートが入り、AGENTS.md に該当行が残る
- `--harness claude`: .codex/・.gemini/・codex.md・antigravity.md・codex-worker.md が無く、AGENTS.md の表に Codex と agy の行が無い
- `--base`: 省略時に dev ブランチがあれば dev、無ければ main。AGENTS.md の「プロジェクト固有」にマージ先が書かれる
- 既存ファイル: 違う内容の AGENTS.md があれば残り、AGENTS.md.dot-agent.new ができ、終了コード 2。.gitignore は行が足される
- 2回目の実行は何も変えず 0
- `--update`: 手を入れていないファイルは更新され、手を入れたファイルには .new ができる
- `--dry-run`: 対象が何も変わらない
- git リポジトリでない対象は終了コード 1
- manifest.txt の全パスが dot-agent に存在する

## spec レビュー(Codex・Neon)で確定した規定(上の R1〜R6 より優先)

- R7. コピー元: manifest のディレクトリは dot-agent の `git ls-files` で展開し、中身は `git show HEAD:<パス>` から取る
  (未追跡・未コミットのファイルを持ち込まない)。コピー元のシンボリックリンクは配らない。manifest に glob は書かない
  (ディレクトリかファイルを1つずつ書く)。3列目に `seed` と書いたパスは「無ければ作る。以後は触らない・記録しない」
  (docs/knowledge/insights.md の見出しだけのひな形 init/insights.md をここに置く)。dot-agent の LICENSE は
  `.agents/LICENSE.dot-agent` として配る(対象のライセンスにはしない)。
- R8. 対象の検査: `git -C <対象> rev-parse --show-toplevel` の実パスが対象の実パスと一致しないとき(サブディレクトリ・
  git でない)と、対象が dot-agent 自身のときは終了コード 1。書き込むパスの途中のディレクトリや、パス自体が
  シンボリックリンクなら書かずに競合として扱う(`.new` も置かず一覧に出し、終了コード 2)。`.git/`・`.env`・
  `.env.example` 以外の `.env.*` には書かない。
- R9. `.gitignore`: dot-agent の `.gitignore` 全体ではなく `init/gitignore`(秘密情報・`.worktree/`・ハーネスの個人ファイルの
  行だけ)を使う。対象に無い行だけを、`# dot-agent` の見出し行の後に末尾へ足す(末尾に改行が無ければ先に足す)。
  導入記録には入れず、`--update` でも足りない行を足すだけ。
- R10. `--update` は3つの内容で判定する: 記録のハッシュ(前回配ったもの=base)、対象の今の内容(current)、
  新しく配る内容(new)。current=new → 何もしない / current=base → new で上書き / base=new → 何もしない(利用者の
  編集を残す)/ それ以外 → `.new` を置く。記録の base は、上書きしたとき、または今の内容が new と同じときに new に更新し、`.new` を置いたときは
  前の base のまま残す。初回に同じ内容だったファイルは記録する。記録に無いファイルは R2 どおり。記録が無い・
  壊れているときの `--update` は終了コード 1。`.dot-agent.new` は毎回作り直す(利用者は `.new` を編集せず、
  本体に取り込んでから消す)。権限はファイルを新しく作るか上書きするときだけコピー元に合わせる。
  `--update` で選ばなくなった・配らなくなったファイルは消さず、「不要になったファイル」として一覧に出す。
- R11. 入口とリンク: 対象の `tools/link-agents.sh` ではなく、**dot-agent 側の** `tools/link-agents.sh sync` を
  `LINK_AGENTS_ROOT=<対象>` で実行する。`.claude` がシンボリックリンクなら実行しない(競合として報告)。
  link-agents.sh は `.agents/harness/claude-code.md` が無いとき Claude 用の入口(CLAUDE.md)と `.claude/` の
  リンクを作らず検査もしない(dot-agent 自身の挙動は変わらない)。sync が入口の競合(取り込みの無い手書きの
  CLAUDE.md など)で 1 を返したら、init は失敗ではなく競合として扱い終了コード 2 にする。
- R12. リンク切れを作らない: 最小構成・`--with product`・各ハーネス単独(claude だけ / codex だけ / agy だけ)の
  すべてで、導入後の対象に dot-agent の `tools/check-links.sh <対象>` が ALL LINKS OK になること。
  そのために core の文書からオプション・選ばないハーネスのファイルへのリンクは、印(R3)を付けた行にまとめるか、
  リンクにせずパスの文字列にする(例: cli-best-practices.md の output-styles、workflows.md の pitch-deck、
  AGENTS.md の1行に複数のリンクを並べた行は行を分ける)。
- R13. マージ先: bolt・sanitize の `scan --diff main` などの `main` 前提の書き方は「マージ先ブランチ
  (AGENTS.md の「プロジェクト固有」)」に合わせた書き方(例: `--diff origin/<マージ先>`)にする。
- R14. `--issue`: 本文は `init/setup-issue.md`(マージ先・使うハーネス・入れたモジュールを埋め込む)。項目は
  「プロジェクト固有」欄の記入(技術スタック・テストコマンド=正式グリーン判定)/ `.env.example` に必要な変数を書く /
  マージ先ブランチ(dev なら作成と保護設定)/ CI のひな形 / `.dot-agent.new` の取り込み / 個人設定(auto モード)の確認。
  `gh` が無い・`origin` が無いときは issue を作らず手順を表示する(終了コードは変えない)。同じタイトルの開いた
  issue があれば作らない。`--dry-run` では作らず表示だけ。テストは PATH の先頭に置いた `gh` のスタブで確かめる。
- R15. テストの追加(R6 に加えて): 未追跡ファイルを持ち込まない / 対象のシンボリックリンク(外を指す・切れた)には
  書かない / `.gitignore` の末尾改行なし・既存行の保持 / 実行権限 / `--update` の4分岐(上書き・利用者の編集を残す・
  `.new`・何もしない)と記録の引き継ぎ・記録が無いときの 1 / insights.md の seed / `--harness codex` で Claude 用の
  入口が無い / `--base` の origin/dev 検出と明示指定 / 不正な引数で 1 / サブディレクトリと dot-agent 自身で 1 /
  `--issue` のスタブ(作成・重複防止・gh 無し)/ R12 のリンク検査。

## 実装レビューで確定した規定(R10・R8・R14 を補う)

- R16. `--update` で記録にあるのに対象から消えているファイルは作り直さず「利用者が削除したファイル」として出し、記録から外す。
  選ばなくなった・配らなくなったファイルは、対象にあるものだけ「不要になったファイル」として出し、記録から外す(消さない)。
- R17. dot-agent 自身の判定は `git rev-parse --git-common-dir` の実パスで行う(worktree 経由も拒否)。導入記録がファイルでないときの
  `--update` は 1。ディレクトリの展開は記録したコミットの `git ls-tree -r`。`gh` は `GH_REPO` を外して対象の中で実行する。
