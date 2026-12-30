# dot-agent

マルチエージェント開発のテンプレートフレームワーク(MIT License)。
指揮者(既定: Claude Code)と奏者(既定: Codex / Antigravity(Gemini))が、
企画(PRFAQ・UX調査)から設計・実装・テスト・リリースまでを **bolt** という
小さなサイクルで回し続ける。

## 前提ツール

- **必須はエージェントCLIどれか1つ**(既定編成なら Claude Code)。
- 委譲先(Codex の `codex exec`、Antigravity の `agy` やプラグイン等)は**無くても始められる**:
  エージェント編成表([roster.md](docs/process/roster.md))の「代替」列に従い、検索は指揮者自身の WebSearch、
  実装は指揮者が自分で行う。レビューは cross-reviewer subagent(別コンテキスト)で行い、
  同モデルレビューになる旨を記録する(review.md のフォールバック規定)。委譲先を後から足すときは
  [cli-routing の呼び出し方](.agents/skills/cli-routing/SKILL.md)(ヘッドレスCLIの
  汎用経路を含む)と [skill-install](.agents/skills/skill-install/SKILL.md)(外部スキルの
  安全な導入)を参照。
- Claude Code / Codex / Antigravity / DeepSeek Harness のどれでも AGENTS.md を起点に使える
  (Codex・Antigravity は AGENTS.md と `.agents/skills/` をネイティブに読み、Claude Code は CLAUDE.md と
  `.claude/skills/` のリンク経由で同じものを読む。CLI ごとの入口は AGENTS.md「自分のハーネスの固有事項」)。

## 思想(3行)

1. **小さく回す** — 1トピック=1 bolt=1ブランチ。`bolt_max_size` の範囲で必ず収束させる。
2. **止まり方を決めておく** — 全フェーズの成果物を「計画→作成→検証→相互レビュー→収束」の
   小ループで作り、回数上限([lifecycle.md](docs/process/lifecycle.md) の収束パラメータで調整可)で打ち切って
   記録し、人間に渡す。
3. **単一ソース** — 全ハーネス共通の常時コンテキストは AGENTS.md だけ(軽く保ち、詳細はスキルと docs を必要なときに読む)。
   ハーネスごとの違いは `.agents/harness/<名前>.md` に書き、共通の内容を重複させない。

## 導入手順

dot-agent は dotfiles のように手元に1つ置き、プロジェクトごとに `init.sh` で必要なものだけを入れる。

**端末ごとに1回** — このリポジトリを clone する(例: `~/dot-agent`)。使うハーネス(Claude Code・Codex・agy)を入れて
ログインし、auto モードの個人設定を入れる(例は [cli-routing](.agents/skills/cli-routing/SKILL.md) の「権限で止まらないコマンドの書き方」)。

**新しいリポジトリを作る(1コマンド)**

```sh
~/dot-agent/init.sh ~/develop/<名前> --new --github private [--with product,adhd] [--harness claude,codex,agy] [--base dev]
```

ディレクトリ作成・`git init`・導入・git hook の有効化・最初のコミット・GitHub のリポジトリ作成と push・セットアップ issue
までを行う(`--github` を省けばローカルだけ)。できるものは次のとおりで、どれもそのプロジェクト向けに書き換えて使う。

| 書き換えるもの | 中身 |
|---|---|
| `AGENTS.md` の「プロジェクト固有」 | 技術スタック・正式グリーン判定のテストコマンド・マージ先 |
| `docs/steering/{product,tech,architecture}.md` | プロダクト・技術・構造の方針(`--update` で上書きしない) |
| `.env.example` | アプリに要る環境変数の名前とデフォルト値 |
| `docs/process/*.md`・`.agents/skills/` | git・テスト・レビュー・進め方の型(workflows)。合わなければ直す |
| `docs/product/templates/`(`--with product`) | PRFAQ・UX 調査・ユーザーストーリー・UX 設計 |

追加モジュール(`--with`)は既定ではどれも入らず、要るものだけを `,` で並べて選ぶ。あとから足すときは
`--update --with <今のもの>,<足すもの>` とする(並べたものだけになる)。

| モジュール | 入るもの |
|---|---|
| `product` | 企画・UX のスキル(prfaq・ux-research・user-story・ux-design)とテンプレート |
| `adhd` | [i-have-adhd](https://github.com/ayghri/i-have-adhd)(MIT)。返答を「次の一手から・番号付きの手順・前置きとまとめなし」の形にするスキル。Claude Code(`/i-have-adhd`)と Codex(`$i-have-adhd`)では明示的に呼んだときだけ効き、「stop adhd mode」まで続く(agy が自動で呼ばないことは未確認) |

次に Claude Code で「セットアップ issue を bolt で進めて」と頼む。以後は1つの機能につき1つの issue を立て、
AGENTS.md の基本ワークフローでマージ先に入れる。

**既存のリポジトリに入れる** — リポジトリのルートで `~/dot-agent/init.sh . [--with product] [--harness …] [--base dev|main] --issue`。
既存のファイルは上書きせず `<名前>.dot-agent.new` を置く(終了コード 2)。中身を取り込んでから `.new` を消す。
`--dry-run` で何をするかだけを表示する。

**dot-agent を更新したら** — `~/dot-agent/init.sh . --update`。手を入れていないファイルだけを更新し、手を入れたファイルには
`.new` を置く。導入した内容は `.agents/dot-agent.json` に記録される。

## 全体マップ

| パス | 役割 |
|---|---|
| `AGENTS.md` | ★全ハーネス共通の常時コンテキスト(基本ワークフロー・役割・原則・禁止事項・スキルと文書の参照表)。詳細はスキルと docs を必要なときに読む |
| `.agents/harness/` | ハーネスごとの固有事項(モデルの指定方法・スキルやプラグインの仕組み・権限) |
| `docs/process/roster.md` | エージェント編成と規模別のモデル割り当て |
| `CLAUDE.md` / `GEMINI.md` | 入口。CLAUDE.md は AGENTS.md と `.agents/harness/claude-code.md` を `@` で取り込み、GEMINI.md は `.agents/harness/antigravity.md` へのリンク(agy は AGENTS.md も読む) |
| `.agents/` | CLI に依存しない正本(スキル・エージェント定義・権限スコープと検出のリスト)。Codex・Antigravity は `.agents/skills/` を自動発見する |
| `.claude/skills/` `.claude/agents/` | Claude Code 用の `.agents/` へのシンボリックリンク。`tools/link-agents.sh sync` で作る |
| `.agents/skills/bolt/` | 1サイクルの進行役(開始→フェーズ判定→収束チェック) |
| `.claude/output-styles/fable-mode.md` | Sonnet/Opus向け報告スタイル補強(結論先行・境界意識)。`/config`でオプトイン |
| `.agents/skills/cli-routing/` | CLI 使い分けの判断表・委譲の損益分岐・失敗時フォールバック |
| `.agents/skills/cross-review/` | クロスモデルレビューの実行手順(依頼の型・往復プロトコル・採否記録) |
| `tools/` | check-links.sh: リンク検証(このリポジトリの正式グリーン判定。既知の制限: コードブロック内のリンク記法も検査対象のため、実在しない例をリンク記法で書かない)。new-bolt.sh: bolt 開始(worktree・ブランチ・work dir)の一括作成。search-knowledge.sh: 知見の3層(insights.md・git log・issue/PR)横断検索 |
| `.agents/skills/prfaq/` `.agents/skills/ux-research/` | 上流フェーズのスキル(企画・調査) |
| `.agents/skills/user-story/` `.agents/skills/ux-design/` | UXフェーズのスキル(ストーリー・体験設計) |
| `.agents/agents/` | codex-worker / ux-researcher / cross-reviewer subagent |
| `docs/process/` | lifecycle / git / test / review / release / workflows(ユースケース別プロファイル)のプロセスと収束ルール |
| `docs/product/templates/` | PRFAQ / UX調査 / ユーザーストーリー / UX設計 / Lean Canvas / ピッチ資料 テンプレート |
| `docs/design/templates/` | design-doc / ADR / steering(プロダクト・技術・構造の方針)のテンプレート |
| `docs/work/` | bolt の一時作業場(1 bolt = 1 ディレクトリ。merge 時に削除) |
| `docs/knowledge/` | 知見の永続化(忘却防止の dump 先。insights.md が正) |
| `.gitignore` | 秘密情報・OS/エディタゴミ・生成物の混入防御 |

## 設定ファイルの方針

- `.claude/settings.json` — credentials・PII の読み込みと、外部送信・push の可能性があるときだけ確認し、
  それ以外(クラウドへのデプロイ・削除を含む)は自動実行にする。Bash 全般・どこでもの読み取り・
  リポジトリとホーム配下と /tmp への書き込みを allow、秘密情報(`.env`・`.env.example` 以外の `.env.*`・鍵・
  credentials・`~/.ssh` 等。どのディレクトリでも)の読み書きを ask(権限ルールは除外を書けないため、`.env.*` は
  `.env.local`・`.env.production` など代表的な名前だけ)。push・PR マージ・データ送信(`curl -d`・`scp host:` 等)は
  PreToolUse フック `tools/guard-bash.sh` が ask にする。ただし auto モードではフックは秘密情報だけを見て、
  push・PR・送信は auto モードの分類器に任せる(ask ルールやフックの ask は分類器より優先され、毎回確認が出るため)。
  個人設定で auto モードを既定にする例は [cli-routing](.agents/skills/cli-routing/SKILL.md) の
  「権限で止まらないコマンドの書き方」。
  `blockReadsOutsideWorkingDirectories` はユーザー設定でも有効にしない(作業ディレクトリ外の
  参照が毎回止まり、シェルが解析できないコマンドも必ず確認になるため)。
- `.codex/config.toml` — worker 用途のため `workspace-write` サンドボックス+ネットワーク遮断。
  モデルと effort の既定値は roster.md「モデル割り当て」の標準規模・実装に合わせてある。
- `.codex/hooks.json` / `.agents/hooks.json` — Codex・Antigravity の PreToolUse フックから
  `tools/guard-bash.sh` を呼び、秘密情報に触れるコマンド・push・PR マージ・外部送信を拒否する。
  Codex のプロジェクトフックは初回と `hooks.json` の更新後に信頼の承認が必要。
- 共通ガードの対象はシェル実行(Claude Code の Bash・Codex の Bash・Antigravity の run_command)。
  MCP や専用のファイルツールは対象外。Claude Code のファイルツールでは権限ルールの ask が秘密情報を保護する。
- コミット・push の内容を検査する Git hook の設定は [git.md](docs/process/git.md#git-hook-の有効化) を参照。
- `.gemini/settings.json` — Gemini CLI 用(agy は読まない)。AGENTS.md をコンテキストとして読み、自動承認は off、
  破壊的コマンドを除外する例。

- `.agents/allowlist.txt` / `.agents/denylist.txt` — リポジトリ外のディレクトリ(他アプリ・
  共有ライブラリ・システム設定など)の権限スコープを1行1パスで登録する。denylist(秘密情報の
  既定値入り・コミット済み)は読み書きとも拒否し、常に優先する。allowlist は書き込み(`rw`)と
  委譲先に渡すディレクトリの登録に使う(`blockReadsOutsideWorkingDirectories` を有効にした環境では
  読み取りの許可範囲にもなる)。allowlist は個人のパスを書くため
  gitignore 済みで、`.agents/allowlist.example.txt` をコピーして作る。clone 直後と、Claude Code を
  起動する作業ツリーごとに `tools/dir-access.sh sync` を1回実行して `.claude/settings.local.json` に
  反映する(未実行だと既定の denylist も Claude Code に反映されない)。Codex・agy へは
  `tools/dir-access.sh args codex|agy` の出力を `--add-dir` 引数として渡す。

いずれも「プラクティスの出発点」であり、導入プロジェクトのポリシーに合わせて調整する。

## チュートリアル: 最初の bolt(企画の例)

```
you    > 「<あなたのサービス案>」を企画したい。boltを始めて。
claude > (boltスキル) issue を作成し、worktree でブランチ bolt/<issue番号>-<topic> を
         作成、docs/work/<topic>/intent.md を一緒に記入
claude > (prfaqスキル) 顧客課題→プレスリリース→FAQ の順に prfaq.md を作成
claude > 内部FAQで答えられなかった仮説を ux-research スキルへ。
         Web調査は編成表の担当(既定: Antigravity)に委譲し、出典付きダイジェストで受領
claude > 仮説判定が出たら user-story スキルでペルソナとMVPスライスを作り、
         ux-design スキルで画面フロー・情報設計に落とす
claude > その上で spec.md(要件)へ。実装 bolt は別途分割して起票
claude > 検証記録を PR 本文に書き、知見を docs/knowledge/ に dump、work を片付けて
         squash merge(issue 自動クローズ)→ bolt 収束
```

実装 bolt でも流れは同じで、フェーズ 7〜9(設計→実装→テスト)では
[docs/process/test.md](docs/process/test.md) の収束条件と
[cli-routing](.agents/skills/cli-routing/SKILL.md) の委譲判断が効く。

## このリポジトリ自体の開発

フレームワーク自体の変更も bolt として回す(ドッグフーディング)。経緯は git 履歴と
issue / PR に、運用知見は [docs/knowledge/insights.md](docs/knowledge/insights.md) にある。
