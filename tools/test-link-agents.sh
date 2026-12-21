#!/usr/bin/env bash
# tools/link-agents.sh のテスト。一時ディレクトリに正本(.agents/)を作り、LINK_AGENTS_ROOT で対象を差し替える。
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/link-agents.sh"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAILED=0
TEST_ROOT="$(mktemp -d)"
trap '/bin/rm -rf "$TEST_ROOT"' EXIT

assert() { # <desc> <expected_exit> <actual_exit> <output> [expected_substring]
  local desc="$1" expected="$2" actual="$3" output="$4" substr="${5:-}"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $desc (exit: expected=$expected actual=$actual)"; echo "--- output ---"; echo "$output"
    FAILED=1; return
  fi
  if [ -n "$substr" ] && ! printf '%s' "$output" | grep -qF -- "$substr"; then
    echo "FAIL: $desc (output missing: $substr)"; echo "--- output ---"; echo "$output"
    FAILED=1; return
  fi
  echo "PASS: $desc"
}

run() { # 結果を OUT と CODE に入れる
  OUT="$(LINK_AGENTS_ROOT="$TEST_ROOT" /bin/bash "$SCRIPT" "$@" 2>&1)"; CODE=$?
}

mkdir -p "$TEST_ROOT/.agents/harness"
printf '# c\n' > "$TEST_ROOT/.agents/harness/claude-code.md"
mkdir -p "$TEST_ROOT/.agents/skills/alpha" "$TEST_ROOT/.agents/skills/beta" "$TEST_ROOT/.agents/agents"
printf -- '---\nname: alpha\n---\n' > "$TEST_ROOT/.agents/skills/alpha/SKILL.md"
printf -- '---\nname: beta\n---\n' > "$TEST_ROOT/.agents/skills/beta/SKILL.md"
printf -- '---\nname: worker\n---\n' > "$TEST_ROOT/.agents/agents/worker.md"

run check
assert "リンクが無ければ check は 1" 1 "$CODE" "$OUT" '.claude/skills/alpha'
assert "エージェント定義の欠落も報告" 1 "$CODE" "$OUT" '.claude/agents/worker.md'

run sync
assert "sync はリンクを作る" 0 "$CODE" "$OUT"
[ "$(readlink "$TEST_ROOT/.claude/skills/alpha")" = '../../.agents/skills/alpha' ]
assert "スキルのリンク先は相対パス" 0 "$?" "$(readlink "$TEST_ROOT/.claude/skills/alpha")"
[ "$(readlink "$TEST_ROOT/.claude/agents/worker.md")" = '../../.agents/agents/worker.md' ]
assert "エージェント定義のリンク先は相対パス" 0 "$?" "$(readlink "$TEST_ROOT/.claude/agents/worker.md")"
grep -q 'name: beta' "$TEST_ROOT/.claude/skills/beta/SKILL.md"
assert "リンク経由で SKILL.md を読める" 0 "$?" ''
run check
assert "sync 後の check は 0" 0 "$CODE" "$OUT"

/bin/rm "$TEST_ROOT/.claude/skills/beta"
ln -s ../../.agents/skills/alpha "$TEST_ROOT/.claude/skills/beta"
run check
assert "リンク先違いを報告" 1 "$CODE" "$OUT" '.claude/skills/beta'
run sync
assert "リンク先違いを直す" 0 "$CODE" "$OUT"
[ "$(readlink "$TEST_ROOT/.claude/skills/beta")" = '../../.agents/skills/beta' ]
assert "直したリンク先" 0 "$?" "$(readlink "$TEST_ROOT/.claude/skills/beta")"

/bin/rm -r "$TEST_ROOT/.agents/skills/beta"
run check
assert "正本の無いリンクを報告" 1 "$CODE" "$OUT" '.claude/skills/beta'
run sync
assert "正本の無いリンクを消す" 0 "$CODE" "$OUT"
[ ! -e "$TEST_ROOT/.claude/skills/beta" ] && [ ! -L "$TEST_ROOT/.claude/skills/beta" ]
assert "消えたリンク" 0 "$?" ''

mkdir -p "$TEST_ROOT/.agents/skills/nomd"
run check
assert "SKILL.md の無いディレクトリはスキルとして扱わない" 0 "$CODE" "$OUT"

mkdir -p "$TEST_ROOT/.claude/skills/local"
printf 'x\n' > "$TEST_ROOT/.claude/skills/local/SKILL.md"
run check
assert "リンクでない実体を報告" 1 "$CODE" "$OUT" '.claude/skills/local'
run sync
assert "リンクでない実体があると sync は 1" 1 "$CODE" "$OUT" '.claude/skills/local'
[ -f "$TEST_ROOT/.claude/skills/local/SKILL.md" ]
assert "実体は消さない" 0 "$?" ''
/bin/rm -r "$TEST_ROOT/.claude/skills/local"

ln -s /nonexistent/elsewhere "$TEST_ROOT/.claude/skills/foreign"
run check
assert ".agents 以外を指すリンクは管理外として残す" 0 "$CODE" "$OUT"
run sync
[ -L "$TEST_ROOT/.claude/skills/foreign" ]
assert "管理外のリンクは消さない" 0 "$?" ''

/bin/rm "$TEST_ROOT/.claude/skills/alpha"
ln -s /personal/alpha "$TEST_ROOT/.claude/skills/alpha"
run sync
assert "正本と同名の管理外リンクは衝突として報告" 1 "$CODE" "$OUT" '.claude/skills/alpha'
[ "$(readlink "$TEST_ROOT/.claude/skills/alpha")" = /personal/alpha ]
assert "同名の管理外リンクを置き換えない" 0 "$?" ''
/bin/rm "$TEST_ROOT/.claude/skills/alpha"; ln -s ../../.agents/skills/alpha "$TEST_ROOT/.claude/skills/alpha"

mkdir -p "$TEST_ROOT/.agents/skills/gamma"; printf 'x\n' > "$TEST_ROOT/.agents/skills/gamma/SKILL.md"
run sync
/bin/rm "$TEST_ROOT/.agents/skills/gamma/SKILL.md"
run check
assert "SKILL.md が消えたスキルのリンクを報告" 1 "$CODE" "$OUT" '.claude/skills/gamma'
run sync
[ ! -L "$TEST_ROOT/.claude/skills/gamma" ]
assert "SKILL.md が消えたスキルのリンクを消す" 0 "$?" ''

printf '# x\n' > "$TEST_ROOT/AGENTS.md"
mkdir -p "$TEST_ROOT/.agents/harness"
printf '# c\n' > "$TEST_ROOT/.agents/harness/claude-code.md"
printf '# a\n' > "$TEST_ROOT/.agents/harness/antigravity.md"
run check
assert "AGENTS.md があるのに CLAUDE.md が無ければ報告" 1 "$CODE" "$OUT" 'CLAUDE.md'
assert "AGENTS.md があるのに GEMINI.md が無ければ報告" 1 "$CODE" "$OUT" 'GEMINI.md'
run sync
assert "sync で入口がそろう" 0 "$CODE" "$OUT"
[ ! -L "$TEST_ROOT/CLAUDE.md" ] && grep -qx '@AGENTS.md' "$TEST_ROOT/CLAUDE.md" &&
  grep -qx '@.agents/harness/claude-code.md' "$TEST_ROOT/CLAUDE.md"
assert "sync は AGENTS.md と固有ファイルを取り込む CLAUDE.md を作る" 0 "$?" ''
[ "$(readlink "$TEST_ROOT/GEMINI.md")" = .agents/harness/antigravity.md ]
assert "sync は GEMINI.md を agy の固有ファイルへのリンクにする" 0 "$?" ''
run check
assert "入口がそろっていれば 0" 0 "$CODE" "$OUT"

printf '%s\n' '# 自分で書いた CLAUDE.md' '@AGENTS.md' '@.agents/harness/claude-code.md' '独自の指示' > "$TEST_ROOT/CLAUDE.md"
run check
assert "必要な取り込みがある独自の CLAUDE.md はそのまま認める" 0 "$CODE" "$OUT"
printf '@AGENTS.md\n' > "$TEST_ROOT/CLAUDE.md"
run check
assert "固有ファイルを取り込まない CLAUDE.md を報告" 1 "$CODE" "$OUT" 'claude-code.md'
printf '%s\n' '@AGENTS-md' '@.agents/harness/claude-code.md' > "$TEST_ROOT/CLAUDE.md"
run check
assert "AGENTS.md に似た名前の取り込みは認めない" 1 "$CODE" "$OUT" 'CLAUDE.md'
printf 'diverged\n' > "$TEST_ROOT/CLAUDE.md"
run check
assert "AGENTS.md を取り込まない CLAUDE.md を報告" 1 "$CODE" "$OUT" 'CLAUDE.md'
run sync
grep -qx 'diverged' "$TEST_ROOT/CLAUDE.md"
assert "sync は手で書いた CLAUDE.md を書き換えない" 0 "$?" ''

/bin/rm "$TEST_ROOT/CLAUDE.md" "$TEST_ROOT/GEMINI.md"
ln -s AGENTS.md "$TEST_ROOT/CLAUDE.md"; ln -s AGENTS.md "$TEST_ROOT/GEMINI.md"
run check
assert "旧形式(AGENTS.md へのリンク)の CLAUDE.md を報告" 1 "$CODE" "$OUT" 'CLAUDE.md'
[ "$(printf '%s\n' "$OUT" | grep -c 'CLAUDE.md')" -eq 1 ]
assert "旧形式の CLAUDE.md は1件だけ報告する" 0 "$?" "$OUT"
assert "旧形式の GEMINI.md を報告" 1 "$CODE" "$OUT" 'GEMINI.md'
run sync
[ ! -L "$TEST_ROOT/CLAUDE.md" ] && grep -qx '@AGENTS.md' "$TEST_ROOT/CLAUDE.md" &&
  [ "$(readlink "$TEST_ROOT/GEMINI.md")" = .agents/harness/antigravity.md ]
assert "sync は旧形式の入口を新しい形に移す" 0 "$?" ''

printf 'diverged\n' > "$TEST_ROOT/GEMINI.md.tmp"; /bin/rm "$TEST_ROOT/GEMINI.md"; mv "$TEST_ROOT/GEMINI.md.tmp" "$TEST_ROOT/GEMINI.md"
run check
assert "GEMINI.md が実体なら報告" 1 "$CODE" "$OUT" 'GEMINI.md'
/bin/rm "$TEST_ROOT/GEMINI.md"; run sync
/bin/rm "$TEST_ROOT/.agents/harness/antigravity.md"
run check
assert "固有ファイルが消えて切れた GEMINI.md を報告" 1 "$CODE" "$OUT" 'GEMINI.md'
run sync
[ ! -L "$TEST_ROOT/GEMINI.md" ]
assert "sync は切れた GEMINI.md を消す" 0 "$?" ''
ln -s /nonexistent/custom.md "$TEST_ROOT/GEMINI.md"
run sync
[ "$(readlink "$TEST_ROOT/GEMINI.md")" = /nonexistent/custom.md ]
assert "sync は管理外の切れたリンクを消さない" 0 "$?" ''
/bin/rm "$TEST_ROOT/GEMINI.md"
printf '# a\n' > "$TEST_ROOT/.agents/harness/antigravity.md"; run sync

ln -s ../../.agents/skills/alpha "$TEST_ROOT/.claude/skills/old"
ln -s ../../.agents/denylist.txt "$TEST_ROOT/.claude/agents/foo.txt"
printf 'x\n' > "$TEST_ROOT/.agents/denylist.txt"
run check
assert "名前とリンク先が合わない管理リンクを報告" 1 "$CODE" "$OUT" '.claude/skills/old'
assert "正本でないファイルを指す管理リンクを報告" 1 "$CODE" "$OUT" '.claude/agents/foo.txt'
run sync
[ ! -L "$TEST_ROOT/.claude/skills/old" ] && [ ! -L "$TEST_ROOT/.claude/agents/foo.txt" ]
assert "合わない管理リンクを消す" 0 "$?" ''

/bin/rm "$TEST_ROOT/.claude/agents/worker.md"
ln -s ../../.agents/agents/missing.md "$TEST_ROOT/.claude/agents/worker.md"
run check
assert "エージェント定義のリンク先違いを報告" 1 "$CODE" "$OUT" '.claude/agents/worker.md'
run sync
[ "$(readlink "$TEST_ROOT/.claude/agents/worker.md")" = '../../.agents/agents/worker.md' ]
assert "エージェント定義のリンク先を直す" 0 "$?" ''
mkdir -p "$TEST_ROOT/.claude/agents/my-agent"
run check
assert ".claude/agents の実体ディレクトリを報告" 1 "$CODE" "$OUT" '.claude/agents/my-agent'
/bin/rm -r "$TEST_ROOT/.claude/agents/my-agent"

/bin/rm -r "$TEST_ROOT/.claude/skills"; printf 'x\n' > "$TEST_ROOT/.claude/skills"
run sync
assert "リンクを作れなければ sync は 1" 1 "$CODE" "$OUT"
/bin/rm "$TEST_ROOT/.claude/skills"
run sync

/bin/rm "$TEST_ROOT/.agents/harness/claude-code.md"
printf '手書きの入口\n' > "$TEST_ROOT/CLAUDE.md"
mkdir -p "$TEST_ROOT/.claude/skills/local"
run check
assert "Claude 固有ファイル無しでは Claude の入口とリンクを検査しない" 0 "$CODE" "$OUT"
run sync
assert "Claude 固有ファイル無しでは Claude の入口とリンクを同期しない" 0 "$CODE" "$OUT"
grep -Fx '手書きの入口' "$TEST_ROOT/CLAUDE.md" >/dev/null && [ -d "$TEST_ROOT/.claude/skills/local" ]
assert "Claude 固有ファイル無しでは既存の設定を残す" 0 "$?" ''

/bin/rm -r "$TEST_ROOT/.claude" "$TEST_ROOT/CLAUDE.md"
/bin/rm "$TEST_ROOT/GEMINI.md"
run sync
assert "agy のみでも同期できる" 0 "$CODE" "$OUT"
[ ! -e "$TEST_ROOT/.claude" ] && [ ! -e "$TEST_ROOT/CLAUDE.md" ] && [ -L "$TEST_ROOT/GEMINI.md" ]
assert "agy のみなら GEMINI.md だけを作る" 0 "$?" ''

run bogus
assert "不正な引数は 2" 2 "$CODE" "$OUT"

OUT="$(cd "$REPO_ROOT" && /bin/bash "$SCRIPT" check 2>&1)"; CODE=$?
assert "このリポジトリのリンクは揃っている" 0 "$CODE" "$OUT"

[ "$FAILED" -eq 0 ] && echo 'ALL TESTS PASSED'
exit "$FAILED"
