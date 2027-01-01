#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap '/bin/rm -rf "$tmp"' EXIT
src="$tmp/source"
target="$tmp/target with spaces"
outside="$tmp/outside"
record=.agents/dot-agent.json

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
expect() { "$@" || fail "$*"; }
commit_source() {
  git -C "$src" add -A
  git -C "$src" -c user.name=test -c user.email=test@example.com commit -qm "$1"
}
new_target() {
  /bin/rm -rf "$target"
  git init -q -b main "$target"
}
run() {
  local expected="$1" status=0
  shift
  out="$(/bin/bash "$src/init.sh" "$@" 2>&1)" || status=$?
  [ "$status" = "$expected" ] || fail "init $* (expected $expected, got $status)
$out"
}
has() { expect test -f "$target/$1"; }
absent() { [ ! -e "$target/$1" ] && [ ! -L "$target/$1" ] || fail "unexpected: $1"; }
contains() { expect grep -F -- "$2" "$target/$1" >/dev/null; }
lacks() { if grep -F -- "$2" "$target/$1"; then fail "unexpected in $1: $2"; fi; }
linked() {
  LINK_AGENTS_ROOT="$target" /bin/bash "$target/tools/link-agents.sh" check
  /bin/bash "$root/tools/check-links.sh" "$target"
}
hash() { shasum -a 256 < "$1" | awk '{print $1}'; }

mkdir "$src" "$outside"
git -C "$root" archive --format=tar HEAD > "$tmp/source.tar"
tar -xf "$tmp/source.tar" -C "$src"
git init -q -b main "$src"
git -C "$root" diff HEAD -- AGENTS.md docs/process tools/link-agents.sh .agents > "$tmp/working.patch"
if [ -s "$tmp/working.patch" ]; then git -C "$src" apply "$tmp/working.patch"; fi
for path in init.sh init; do
  if [ -e "$root/$path" ]; then cp -Rp "$root/$path" "$src/"; fi
done
git -C "$src" config core.filemode true
git -C "$src" config core.symlinks true
ln -s ../outside "$src/.agents/skills/bolt/source-link"
git -C "$src" add -f .agents/skills/bolt/source-link
commit_source initial
printf 'untracked\n' > "$src/.agents/skills/bolt/untracked"
printf 'uncommitted\n' > "$src/AGENTS.md"
printf 'uncommitted\n' > "$src/.agents/skills/bolt/SKILL.md"
chmod -x "$src/tools/new-bolt.sh"

new_target
run 0 "$target"
for path in AGENTS.md .env.example .gitignore .agents/LICENSE.dot-agent \
  .agents/harness/{claude-code,codex,antigravity,other}.md .claude/settings.json \
  .codex/config.toml .gemini/settings.json CLAUDE.md GEMINI.md \
  docs/design/templates/adr.md docs/knowledge/insights.md tools/new-bolt.sh "$record" \
  .githooks/pre-commit .githooks/pre-push .codex/hooks.json .agents/hooks.json; do has "$path"; done
expect test -x "$target/.githooks/pre-commit"
expect test -x "$target/.githooks/pre-push"
[[ "$out" == *"core.hooksPath .githooks"* ]] || fail "git hook の案内が無い: $out"
for path in .agents/skills/prfaq .env .env.local README.md LICENSE tools/test-init.sh \
  tools/check-links.sh .claude/settings.local.json .claude/output-styles .agents/allowlist.txt \
  .agents/skills/bolt/untracked .agents/skills/bolt/source-link docs/product \
  .agents/skills/i-have-adhd .claude/skills/i-have-adhd init; do absent "$path"; done
lacks AGENTS.md 'option:'
lacks AGENTS.md 'harness:'
lacks AGENTS.md '[ux-design]'
lacks AGENTS.md 'uncommitted'
lacks .agents/skills/cli-routing/SKILL.md 'i-have-adhd'
lacks .agents/skills/bolt/SKILL.md uncommitted
lacks .agents/skills/bolt/SKILL.md 'scan --diff main'
lacks .agents/skills/sanitize/SKILL.md 'scan --diff main'
expect cmp "$src/LICENSE" "$target/.agents/LICENSE.dot-agent"
expect cmp "$src/init/insights.md" "$target/docs/knowledge/insights.md"
contains AGENTS.md 'マージ先ブランチ: `main`'
expect test -x "$target/tools/new-bolt.sh"
linked
expect jq -e --arg source "$(git -C "$src" rev-parse HEAD)" --arg hash "$(hash "$target/AGENTS.md")" '
  .source == $source and .modules == [] and .harness == ["claude","codex","agy"] and .base == "main"
  and .files["AGENTS.md"] == $hash and (.files | has(".gitignore") or has("docs/knowledge/insights.md") | not)
' "$target/$record"
touch -t 200001010000 "$target/AGENTS.md" "$target/$record" "$target/.gitignore"
run 0 "$target"
for path in AGENTS.md "$record" .gitignore; do
  expect test "$(stat -f %Sm -t '%Y%m%d%H%M' "$target/$path")" = 200001010000
done

new_target
run 0 "$target" --with product
has .agents/skills/prfaq/SKILL.md
has docs/product/templates/pitch-deck.md
contains AGENTS.md '[ux-design]'
absent .agents/skills/i-have-adhd
lacks .agents/skills/cli-routing/SKILL.md 'i-have-adhd'
expect jq -e '.modules == ["product"]' "$target/$record"
linked

# 任意のモジュールは個別に選ぶ。i-have-adhd は既定では入れない
new_target
run 0 "$target" --with adhd --harness claude
has .agents/skills/i-have-adhd/SKILL.md
has .agents/skills/i-have-adhd/agents/openai.yaml
has .agents/skills/i-have-adhd/LICENSE
expect cmp "$src/init/optional/i-have-adhd/SKILL.md" "$target/.agents/skills/i-have-adhd/SKILL.md"
expect test -L "$target/.claude/skills/i-have-adhd"
absent .agents/skills/prfaq
contains .agents/skills/cli-routing/SKILL.md 'i-have-adhd'
expect jq -e '.modules == ["adhd"] and (.files | has(".agents/skills/i-have-adhd/SKILL.md"))' "$target/$record"
linked
run 0 "$target" --update
expect jq -e '.modules == ["adhd"] and (.files | has(".agents/skills/i-have-adhd/SKILL.md"))' "$target/$record"
contains .agents/skills/cli-routing/SKILL.md 'i-have-adhd'
run 0 "$target" --update --with product,adhd
run 0 "$target" --update
expect jq -e '.modules == ["product","adhd"] and (.files | has(".agents/skills/i-have-adhd/SKILL.md") and has(".agents/skills/prfaq/SKILL.md"))' "$target/$record"
contains AGENTS.md '[ux-design]'
contains .agents/skills/cli-routing/SKILL.md 'i-have-adhd'
lacks .agents/skills/cli-routing/SKILL.md 'option:'
linked
# 環境の変数は指定とみなさない
new_target
modules=adhd harness=claude run 0 "$target"
absent .agents/skills/i-have-adhd
expect jq -e '.modules == [] and (.harness | length) == 3' "$target/$record"
for bad in adhd,adhd adhd, ,adhd unknown product,unknown; do
  new_target
  run 1 "$target" --with "$bad"
  absent "$record"
done

new_target
printf '#!/bin/sh\nexit 0\n' > "$target/.git/hooks/pre-commit"; chmod +x "$target/.git/hooks/pre-commit"
run 0 "$target"
[[ "$out" == *"既存の hook"* && "$out" != *"core.hooksPath .githooks を実行"* ]] || fail "既存の hook の案内が無い: $out"
new_target
printf '#!/bin/sh\nexit 0\n' > "$target/shared-hook"; chmod +x "$target/shared-hook"
ln -s ../../shared-hook "$target/.git/hooks/pre-push"
run 0 "$target"
[[ "$out" == *"既存の hook"* ]] || fail "シンボリックリンクの既存の hook の案内が無い: $out"
new_target
git -C "$target" config core.hooksPath custom-hooks
run 0 "$target"
[[ "$out" == *"core.hooksPath(custom-hooks)"* ]] || fail "別の hooksPath の案内が無い: $out"
expect test "$(git -C "$target" config core.hooksPath)" = custom-hooks
new_target
run 0 "$target" --dry-run
[[ "$out" != *"core.hooksPath"* ]] || fail "dry-run で hook を案内した: $out"
for harness in claude codex agy; do
  new_target
  run 0 "$target" --harness "$harness"
  linked
  case "$harness" in
    claude)
      for path in .codex .gemini .agents/harness/{codex,antigravity}.md .agents/agents/codex-worker.md GEMINI.md .agents/hooks.json; do absent "$path"; done
      lacks AGENTS.md '| Codex |'
      lacks AGENTS.md '| Antigravity'
      ;;
    codex) absent CLAUDE.md; absent .claude; absent GEMINI.md; absent .agents/hooks.json; has .codex/config.toml; has .codex/hooks.json ;;
    agy) absent CLAUDE.md; absent .claude; absent .codex; has GEMINI.md; has .agents/hooks.json ;;
  esac
done

new_target
git -C "$target" -c user.name=test -c user.email=test@example.com commit -qm initial --allow-empty
git -C "$target" branch dev
run 0 "$target"
contains AGENTS.md 'マージ先ブランチ: `dev`'
new_target
git -C "$target" -c user.name=test -c user.email=test@example.com commit -qm initial --allow-empty
git -C "$target" update-ref refs/remotes/origin/dev HEAD
run 0 "$target"
contains AGENTS.md 'マージ先ブランチ: `dev`'
new_target
run 0 "$target" --base 'release/next'
contains AGENTS.md 'マージ先ブランチ: `release/next`'

new_target
printf 'original\n' > "$target/AGENTS.md"
printf 'custom\n.env' > "$target/.gitignore"
printf 'handwritten\n' > "$target/CLAUDE.md"
printf 'custom example\n' > "$target/.env.example"
mkdir "$target/tools"
printf 'exit 99\n' > "$target/tools/link-agents.sh"
printf 'stale\n' > "$target/AGENTS.md.dot-agent.new"
run 2 "$target"
contains AGENTS.md original
contains AGENTS.md.dot-agent.new 'マージ先ブランチ'
lacks AGENTS.md.dot-agent.new stale
contains CLAUDE.md handwritten
contains .env.example 'custom example'
contains tools/link-agents.sh 'exit 99'
has tools/link-agents.sh.dot-agent.new
expect test -L "$target/GEMINI.md"
[[ "$out" == *AGENTS.md.dot-agent.new* && "$out" == *CLAUDE.md* ]] || fail "$out"
expect test "$(sed -n '1,3p' "$target/.gitignore")" = "$(printf 'custom\n.env\n# dot-agent')"
expect test "$(grep -Fxc .env "$target/.gitignore")" = 1
contains .gitignore .worktree/
lacks .gitignore node_modules/

expect jq -e '.files | has("AGENTS.md") | not' "$target/$record"

new_target
printf '!.env.example\n' > "$target/.gitignore"
printf 'KEY=\n' > "$target/.env.example"
run 2 "$target"
expect test "$(tail -n 1 "$target/.gitignore")" != '.env.*'
git -C "$target" check-ignore -q .env.example && fail ".env.example が無視される"
git -C "$target" check-ignore -q .env || fail ".env が無視されない"
has .env.example.dot-agent.new
contains .env.example 'KEY='
mkdir -p "$tmp/gnu-stat"
expect git -C "$target" check-ignore -q .env.local
cp "$target/.gitignore" "$tmp/ignore-before"
run 2 "$target"
expect cmp -s "$tmp/ignore-before" "$target/.gitignore"
# GNU stat の -f はファイルシステムの情報を出して失敗する
printf '#!/bin/bash\nif [ "$1" = -f ]; then echo "File: filesystem info"; exit 1; fi\nif [ "$1" = -c ] && [ "$2" = %%a ]; then echo 600; exit 0; fi\nexit 1\n' > "$tmp/gnu-stat/stat"
chmod +x "$tmp/gnu-stat/stat"
printf 'custom-only' > "$target/.gitignore"
PATH="$tmp/gnu-stat:$PATH" run 2 "$target"
contains .gitignore custom-only
expect grep -Fxq custom-only "$target/.gitignore"
contains .gitignore .worktree/
expect test "$(stat -f %Lp "$target/.gitignore")" = 600

new_target
ln -s "$outside" "$target/.claude"
ln -s "$outside" "$target/docs"
ln -s "$outside/missing" "$target/AGENTS.md"
ln -s "$outside/missing-ignore" "$target/.gitignore"
printf 'custom\n' > "$target/.env.example"
ln -s "$outside/missing-new" "$target/.env.example.dot-agent.new"
run 2 "$target"
for path in .claude docs AGENTS.md .gitignore .env.example.dot-agent.new; do expect test -L "$target/$path"; done
absent AGENTS.md.dot-agent.new
expect test -z "$(ls -A "$outside")"
[[ "$out" == *.claude* && "$out" == *AGENTS.md* && "$out" == *docs/* ]] || fail "$out"

new_target
ln -s "$outside/new-target" "$target/AGENTS.md.dot-agent.new"
printf 'original\n' > "$target/AGENTS.md"
ln -s "$outside/claude" "$target/CLAUDE.md"
ln -s "$outside/gemini" "$target/GEMINI.md"
run 2 "$target"
expect test -z "$(ls -A "$outside")"
for path in AGENTS.md.dot-agent.new CLAUDE.md GEMINI.md; do expect test -L "$target/$path"; done

new_target
run 0 "$target" --harness claude
mkdir -p "$target/.codex"
printf 'mine\n' > "$target/.codex/config.toml"
run 2 "$target" --update --harness claude,codex
contains .codex/config.toml mine
has .codex/config.toml.dot-agent.new

new_target
mkdir -p "$target/.claude"
ln -s "$outside" "$target/.claude/skills"
run 2 "$target"
expect test -L "$target/.claude/skills"
expect test -z "$(ls -A "$outside")"

new_target
mkdir "$target/.agents"
ln -s "$outside/record" "$target/$record"
run 2 "$target"
expect test -L "$target/$record"
expect test ! -e "$outside/record"
has AGENTS.md

new_target
run 0 "$target" --with product --harness claude --base dev
original_path=tools/new-bolt.sh
conflict_path=tools/guard-bash.sh
edited_path=tools/search-knowledge.sh
same_path=tools/dir-access.sh
old_conflict="$(hash "$target/$conflict_path")"
old_edited="$(hash "$target/$edited_path")"
old_same="$(hash "$target/$same_path")"
printf 'user edit\n' >> "$target/$conflict_path"
printf 'user only\n' >> "$target/$edited_path"
printf 'agreed\n' >> "$target/$same_path"
touch -t 200001010000 "$target/$same_path"
same_before="$(stat -f %m "$target/$same_path")"
printf 'local knowledge\n' >> "$target/docs/knowledge/insights.md"
printf 'new upstream\n' >> "$src/$original_path"
chmod -x "$src/$original_path"
printf 'new guard\n' >> "$src/$conflict_path"
printf 'agreed\n' >> "$src/$same_path"
printf 'new seed\n' >> "$src/init/insights.md"
git -C "$src" add -- "$original_path" "$conflict_path" "$same_path" init/insights.md
git -C "$src" -c user.name=test -c user.email=test@example.com commit -qm upstream
run 2 "$target" --update
contains "$original_path" 'new upstream'
expect test ! -x "$target/$original_path"
contains "$conflict_path" 'user edit'
contains "$conflict_path.dot-agent.new" 'new guard'
contains "$edited_path" 'user only'
absent "$edited_path.dot-agent.new"
absent "$same_path.dot-agent.new"
expect test "$(stat -f %m "$target/$same_path")" = "$same_before"
contains docs/knowledge/insights.md 'local knowledge'
lacks docs/knowledge/insights.md 'new seed'
expect jq -e --arg old "$old_conflict" --arg edited "$old_edited" --arg now_same "$(hash "$target/$same_path")" --arg new "$(hash "$target/$original_path")" '
  .modules == ["product"] and .harness == ["claude"] and .base == "dev"
  and .files["tools/guard-bash.sh"] == $old and .files["tools/search-knowledge.sh"] == $edited
  and .files["tools/new-bolt.sh"] == $new and .files["tools/dir-access.sh"] == $now_same
' "$target/$record"
printf 'stale candidate\n' > "$target/$conflict_path.dot-agent.new"
run 2 "$target" --update
contains "$conflict_path.dot-agent.new" 'new guard'
lacks "$conflict_path.dot-agent.new" 'stale candidate'
cp "$target/$conflict_path.dot-agent.new" "$target/$conflict_path"
/bin/rm "$target/$conflict_path.dot-agent.new"
run 0 "$target" --update
expect jq -e --arg h "$(hash "$target/$conflict_path")" '.files["tools/guard-bash.sh"] == $h' "$target/$record"
/bin/rm "$target/$edited_path"
/bin/rm "$target/docs/product/templates/pitch-deck.md"
run 0 "$target" --update --with '' --harness codex
has .agents/skills/prfaq/SKILL.md
absent "$edited_path"
[[ "$out" == *利用者が削除したファイル* && "$out" == *"$edited_path"* ]] || fail "$out"
[[ "$out" == *不要になったファイル* && "$out" == *docs/product/templates/prfaq.md* ]] || fail "$out"
[[ "$out" != *pitch-deck.md* ]] || fail "$out"
expect jq -e --arg e "$edited_path" '(.files | has($e)) and (.files | has(".agents/skills/prfaq/SKILL.md") | not)' "$target/$record"
run 0 "$target" --update
absent "$edited_path"
[[ "$out" != *不要になったファイル* ]] || fail "$out"

new_target
run 1 "$target" --update
mkdir -p "$target/$record"
run 1 "$target" --update
/bin/rm -r "$target/.agents"
mkdir "$target/.agents"
printf '{"files":{}}\n' > "$target/$record"
run 1 "$target" --update
absent AGENTS.md
new_target
run 0 "$target" --dry-run --with product
[[ "$out" == *AGENTS.md* && "$out" == *product* ]] || fail "$out"
absent AGENTS.md
absent .agents
absent .gitignore
absent CLAUDE.md
mkdir "$target/subdir"
run 1 "$target/subdir"
run 1 "$outside"
run 1 "$src"
git -C "$src" worktree add -q --detach "$tmp/source-worktree"
run 1 "$tmp/source-worktree"
run 1
run 1 "$target" --unexpected
run 1 "$target" --harness
run 1 "$target" --harness claude,unknown
run 1 "$target" --harness claude,
run 1 "$target" --with unknown
run 1 "$target" --base --issue
run 1 "$target" --base 'bad branch'
absent AGENTS.md

tab="$(printf '\t')"
while IFS="$tab" read -r group path mode; do
  case "$group" in ''|\#*) continue ;; esac
  expect test -e "$src/$path"
done < "$src/init/manifest.txt"

# 書き換える前提の方針の文書(seed)
new_target
run 0 "$target"
for name in product tech architecture; do has "docs/steering/$name.md"; contains AGENTS.md "docs/steering/$name.md"; done
contains docs/steering/tech.md '# tech'
expect jq -e '.seeds | index("docs/steering/tech.md") and index("docs/knowledge/insights.md")' "$target/$record"
printf '# 書き換えた方針\n' > "$target/docs/steering/tech.md"
/bin/rm "$target/docs/steering/product.md"
run 0 "$target" --update
contains docs/steering/tech.md '書き換えた方針'
absent docs/steering/product.md
[[ "$out" == *docs/steering/product.md* ]] || fail "消した seed が出ない: $out"
expect jq -e '.seeds | index("docs/steering/product.md")' "$target/$record"

# 新規リポジトリ
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
/bin/rm -rf "$target"
run 0 "$target" --new
expect test -d "$target/.git"
expect test "$(git -C "$target" branch --show-current)" = main
expect test -z "$(git -C "$target" status --porcelain)"
expect test "$(git -C "$target" rev-list --count HEAD)" = 1
expect test "$(git -C "$target" config core.hooksPath)" = .githooks
has docs/steering/architecture.md
contains AGENTS.md 'マージ先ブランチ: `main`'
run 1 "$target" --new
/bin/rm -rf "$target"; mkdir "$target"
run 0 "$target" --new --base dev --with product --harness codex
expect git -C "$target" show-ref --verify --quiet refs/heads/dev
expect git -C "$target" show-ref --verify --quiet refs/heads/main
contains AGENTS.md 'マージ先ブランチ: `dev`'
has .agents/skills/prfaq/SKILL.md
/bin/rm -rf "$target"
run 1 "$target" --new --update
run 1 "$target" --new --dry-run
run 1 "$target" --github private
run 1 "$target" --new --github internal
absent .git
(
  unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export HOME="$tmp/empty-home" XDG_CONFIG_HOME="$tmp/empty-home" GIT_CONFIG_NOSYSTEM=1
  # 名前とメールを推測させない(推測できる端末ではコミットが通ってしまうため)
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true
  mkdir -p "$HOME"
  run 1 "$target" --new
  [[ "$out" == *user.email* ]] || fail "コミットできない理由が出ない: $out"
)
absent .git
/bin/rm -rf "$target"
mkdir "$target"; printf 'x\n' > "$target/.hidden"
run 1 "$target" --new
absent .git
/bin/rm -rf "$target" "$tmp/empty-dir"; mkdir "$tmp/empty-dir"; ln -s "$tmp/empty-dir" "$target"
run 1 "$target/" --new
expect test ! -e "$tmp/empty-dir/.git"
/bin/rm -f "$target"
new_target
run 1 "$target/sub" --new
absent sub
/bin/rm -rf "$target"
run 1 "$target" --new --github ''
run 1 "$target" --new --base HEAD
run 1 "$tmp/-dash" --new
expect test ! -e "$tmp/-dash"
mkdir "$tmp/jq-only"; ln -s "$(command -v jq)" "$tmp/jq-only/jq"
(
  export PATH="$tmp/jq-only:/usr/bin:/bin:/usr/sbin:/sbin"
  if [ -z "$(command -v gh || true)" ]; then
    run 1 "$target" --new --github private
    [[ "$out" == *gh* ]] || fail "gh が無い理由が出ない: $out"
  fi
)
absent .git
mkdir "$target"
out="$(cd "$target" && /bin/bash "$src/init.sh" . --new 2>&1)" || fail "空のディレクトリの中から --new: $out"
contains .agents/dot-agent.json '"base": "main"'
/bin/rm -rf "$target"

# seeds の無い古い導入記録からの更新では、消した insights を作り直さない
new_target
run 0 "$target"
jq 'del(.seeds)' "$target/$record" > "$tmp/legacy.json" && cp "$tmp/legacy.json" "$target/$record"
/bin/rm "$target/docs/knowledge/insights.md" "$target/docs/steering/product.md"
run 0 "$target" --update
absent docs/knowledge/insights.md
has docs/steering/product.md
expect jq -e '.seeds | index("docs/knowledge/insights.md")' "$target/$record"
/bin/rm -rf "$target"

mkdir "$tmp/bin" "$tmp/no-gh"
ln -s "$(command -v jq)" "$tmp/no-gh/jq"
export GH_TEST_DIR="$tmp"
cat > "$tmp/bin/gh" <<'STUB'
#!/bin/bash
set -eu
printf '%s\n' "$*" >> "$GH_TEST_DIR/gh.calls"
printf '%s\n' "${GH_REPO-unset}" >> "$GH_TEST_DIR/gh.repo"
case "$1 $2" in
  'issue list')
    if [ -f "$GH_TEST_DIR/gh.title" ]; then
      jq -n --rawfile title "$GH_TEST_DIR/gh.title" '[{title: $title, number: 1}]'
    else
      printf '[]\n'
    fi
    ;;
  'issue create')
    shift 2
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --title) printf '%s' "$2" > "$GH_TEST_DIR/gh.title" ;;
        --body) printf '%s\n' "$2" > "$GH_TEST_DIR/gh.body" ;;
        --body-file) cp "$2" "$GH_TEST_DIR/gh.body" ;;
        *) exit 9 ;;
      esac
      shift 2
    done
    ;;
  'repo create')
    name="$3"; shift 3
    source=; remote=origin; push=0
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --private|--public) printf '%s\n' "$1" > "$GH_TEST_DIR/gh.visibility" ;;
        --source) source="$2"; shift ;;
        --remote) remote="$2"; shift ;;
        --push) push=1 ;;
        *) exit 9 ;;
      esac
      shift
    done
    git init -q --bare "$GH_TEST_DIR/remote-$name.git"
    if [ -n "${GH_REJECT_DEV-}" ]; then
      printf '#!/bin/sh\nwhile read -r old new ref; do [ "$ref" != refs/heads/dev ] || exit 1; done\n' > "$GH_TEST_DIR/remote-$name.git/hooks/pre-receive"
      chmod +x "$GH_TEST_DIR/remote-$name.git/hooks/pre-receive"
    fi
    git -C "$source" remote add "$remote" "$GH_TEST_DIR/remote-$name.git"
    if [ "$push" -eq 1 ]; then git -C "$source" push -q -u "$remote" HEAD; fi
    ;;
  *) exit 9 ;;
esac
STUB
chmod +x "$tmp/bin/gh"
new_target
(
  export PATH="$tmp/bin:$tmp/no-gh:/usr/bin:/bin:/usr/sbin:/sbin"
  run 0 "$target" --issue
  expect test ! -e "$tmp/gh.calls"
  [[ "$out" == *origin* ]] || fail "$out"
  git -C "$target" remote add origin https://example.invalid/test/project.git
  run 0 "$target" --issue --dry-run
  expect test ! -e "$tmp/gh.calls"
  [[ "$out" == *issue* ]] || fail "$out"
  new_target
  git -C "$target" remote add origin https://example.invalid/test/project.git
  GH_REPO=other/project run 0 "$target" --issue --with product --harness agy --base dev
  expect test "$(sort -u "$tmp/gh.repo")" = unset
  for word in dev agy product '.env.example' '.dot-agent.new' 'CI' 'auto' 'プロジェクト固有'; do
    expect grep -F -- "$word" "$tmp/gh.body"
  done
  run 0 "$target" --issue --with product --harness agy --base dev
  expect test "$(grep -c '^issue create ' "$tmp/gh.calls")" = 1
)
(
  export PATH="$tmp/bin:$tmp/no-gh:/usr/bin:/bin:/usr/sbin:/sbin"
  /bin/rm -f "$tmp/gh.calls" "$tmp/gh.title"
  newrepo="$tmp/new-project"
  out="$(/bin/bash "$src/init.sh" "$newrepo" --new --github private --base dev 2>&1)" || fail "github: $out"
  expect grep -Fx -- '--private' "$tmp/gh.visibility"
  expect grep -F -- 'repo create new-project --private --source' "$tmp/gh.calls"
  expect test "$(grep -c '^issue create ' "$tmp/gh.calls")" = 1
  expect git --git-dir="$tmp/remote-new-project.git" show-ref --verify --quiet refs/heads/main
  expect git --git-dir="$tmp/remote-new-project.git" show-ref --verify --quiet refs/heads/dev
  expect grep -F -- dev "$tmp/gh.body"
  # GitHub の作成に失敗したら、ローカルのリポジトリを残して残りの手順を出す
  printf '#!/bin/bash\nexit 1\n' > "$tmp/fail-bin/gh" 2>/dev/null || { mkdir "$tmp/fail-bin"; printf '#!/bin/bash\nexit 1\n' > "$tmp/fail-bin/gh"; }
  chmod +x "$tmp/fail-bin/gh"
  status=0; out="$(PATH="$tmp/fail-bin:$PATH" /bin/bash "$src/init.sh" "$tmp/failed-project" --new --github public --base dev 2>&1)" || status=$?
  expect test "$status" = 1
  [[ "$out" == *"cd "*"/failed-project"* && "$out" == *"gh repo create failed-project --public"* &&
     "$out" == *"git push -u origin dev"* && "$out" == *"--update --issue"* ]] || fail "残りの手順が出ない: $out"
  expect test "$(git -C "$tmp/failed-project" rev-list --count HEAD)" = 1
  # マージ先ブランチの push だけ失敗したときも、対象へ移ってから続ける手順を出す
  status=0; out="$(GH_REJECT_DEV=1 /bin/bash "$src/init.sh" "$tmp/push-failed" --new --github private --base dev 2>&1)" || status=$?
  expect test "$status" = 1
  [[ "$out" == *"cd "*"/push-failed"* && "$out" == *"git push -u origin dev"* && "$out" == *"--update --issue"* &&
     "$out" != *"gh repo create push-failed"* ]] || fail "push の残りの手順が出ない: $out"
)
(
  export PATH="$tmp/no-gh:/usr/bin:/bin:/usr/sbin:/sbin"
  expect test -z "$(command -v gh || true)"
  run 0 "$target" --issue --with product --harness agy --base dev
  [[ "$out" == *gh* ]] || fail "$out"
)
printf 'ALL TESTS PASSED\n'
