#!/bin/bash
set -Eeuo pipefail
trap 'exit 1' ERR

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
usage() {
  die "usage: $0 <対象ディレクトリ> [--with <product>] [--harness <claude,codex,agy>] [--base <ブランチ>] [--issue] [--dry-run] [--update]"
}
[ "$#" -ge 1 ] || usage
target_arg="$1"
[ -n "$target_arg" ] && [[ "$target_arg" != --* ]] || usage
shift

dry_run=0
update=0
issue=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --with|--harness|--base)
      [ "$#" -ge 2 ] && [[ "$2" != --* ]] || usage
      case "$1" in
        --with) modules="$2" ;;
        --harness) harness="$2" ;;
        --base) base="$2" ;;
      esac
      shift
      ;;
    --issue) issue=1 ;;
    --dry-run) dry_run=1 ;;
    --update) update=1 ;;
    *) usage ;;
  esac
  shift
done

check_base() {
  [ -n "$1" ] && [[ "$1" != -* ]] && git check-ref-format "refs/heads/$1" >/dev/null ||
    die "不正なマージ先ブランチ: $1"
}
check_options() {
  case "$1" in ''|product) ;; *) die "不明なモジュール: $1" ;; esac
  local rest="$2" token seen=,
  while :; do
    token="${rest%%,*}"
    case "$token" in claude|codex|agy) ;; *) die "不明なハーネス: $token" ;; esac
    [[ "$seen" != *,"$token",* ]] || die "ハーネスが重複しています: $token"
    seen="$seen$token,"
    [[ "$rest" == *,* ]] || break
    rest="${rest#*,}"
  done
}
check_options "${modules-}" "${harness-claude,codex,agy}"
if [ "${base+x}" ]; then check_base "$base"; fi

src="$(cd "$(dirname "$0")" && pwd -P)"
target="$(cd -- "$target_arg" 2>/dev/null && pwd -P)" || die "対象を開けません: $target_arg"
top="$(git -C "$target" rev-parse --show-toplevel 2>/dev/null)" || die "対象は git リポジトリではありません: $target"
top="$(cd -- "$top" && pwd -P)"
[ "$top" = "$target" ] || die "対象は git リポジトリのルートを指定してください: $target"
common_dir() { git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null; }
src_common="$(common_dir "$src")" && target_common="$(common_dir "$target")" || die "git の情報を読めません"
[ "$(cd -- "$src_common" && pwd -P)" != "$(cd -- "$target_common" && pwd -P)" ] || die "dot-agent 自身(その worktree を含む)には導入できません"
source_commit="$(git -C "$src" rev-parse --verify HEAD)" || die "コピー元のコミットが見つかりません"

cd "$target"
record=.agents/dot-agent.json
status=0
conflicts=()
conflict() {
  conflicts+=("$1")
  status=2
}
safe_path() {
  local path="$1" parent="$1"
  while [[ "$parent" == */* ]]; do
    parent="${parent%/*}"
    [ ! -L "$parent" ] && { [ ! -e "$parent" ] || [ -d "$parent" ]; } || return 1
  done
  [ ! -L "$path" ] && { [ ! -e "$path" ] || [ -f "$path" ]; }
}
report_conflicts() {
  if [ "$status" -eq 2 ]; then
    printf '競合したパス\n'
    printf '  %s\n' "${conflicts[@]}"
  fi
}

previous='{"files":{}}'
record_safe=1
if ! safe_path "$record"; then
  conflict "$record"
  record_safe=0
  if [ "$update" -eq 1 ]; then die "導入記録がファイルではありません: $record"; fi
elif [ -f "$record" ]; then
  previous="$(jq -ces '
    select(length == 1) | .[0] | select(
      type == "object" and
      (.source | type == "string" and test("^[0-9a-f]{40}([0-9a-f]{24})?$")) and
      (.modules == [] or .modules == ["product"]) and
      (.harness | type == "array" and length > 0 and
        length == (unique | length) and all(.[]; . == "claude" or . == "codex" or . == "agy")) and
      (.base | type == "string") and
      (.files | type == "object" and all(.[]; type == "string" and test("^[0-9a-f]{64}$")))
    )
  ' "$record")" || die "導入記録が壊れています: $record"
  check_base "$(jq -r .base <<< "$previous")"
elif [ "$update" -eq 1 ]; then
  die "導入記録がありません: $record"
fi

if [ "$update" -eq 1 ]; then
  modules="${modules-$(jq -r '.modules | join(",")' <<< "$previous")}"
  harness="${harness-$(jq -r '.harness | join(",")' <<< "$previous")}"
  base="${base-$(jq -r .base <<< "$previous")}"
fi
modules="${modules-}"
harness="${harness-claude,codex,agy}"
if [ ! "${base+x}" ]; then
  if git show-ref --verify --quiet refs/heads/dev || git show-ref --verify --quiet refs/remotes/origin/dev; then
    base=dev
  else
    base=main
  fi
fi

scratch="$(mktemp -d)"
pending=
cleanup() {
  if [ -n "$pending" ]; then /bin/rm -f "$pending"; fi
  /bin/rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

source_git() { git --literal-pathspecs -C "$src" "$@"; }
source_content() { source_git show "$source_commit:$1"; }
manifest_path() {
  local path="$1"
  case "/$path/" in
    *//*|*/./*|*/../*|*/.[gG][iI][tT]/*|*/.[eE][nN][vV]/*) return 1 ;;
  esac
  case "$path" in
    .env.example|.env.example.dot-agent.new) return 0 ;;
    .[eE][nN][vV].*|*/.[eE][nN][vV].*) return 1 ;;
  esac
}

write_file() {
  local input="$1" path="$2" mode="$3" parent=.
  if [ "$dry_run" -eq 1 ]; then
    printf '  作成・更新予定 %s\n' "$path"
    return
  fi
  if [[ "$path" == */* ]]; then parent="./${path%/*}"; fi
  mkdir -p "$parent"
  pending="$(mktemp "$parent/.dot-agent.XXXXXXXX")"
  cat "$input" > "$pending"
  chmod "$mode" "$pending"
  mv -f "$pending" "./$path"
  pending=
  printf '  作成・更新 %s\n' "$path"
}

digest() {
  local sum
  sum="$(shasum -a 256 < "$1")" || return 1
  printf '%s\n' "${sum%% *}"
}
filter_markdown() {
  DOT_AGENT_BASE="$base" awk -v modules=",$modules," -v harness=",$harness,other," -v path="$1" '
    function print_base() { printf "\n- マージ先ブランチ: `%s`\n", ENVIRON["DOT_AGENT_BASE"] }
    path == "AGENTS.md" && $0 == "## プロジェクト固有" {
      print
      in_project = 1
      next
    }
    in_project {
      if (/^## /) {
        print_base()
        print ""
        in_project = 0
      } else {
        if (/^<!-- 導入プロジェクトで追記:/) { print ""; in_example = 1 }
        if (in_example) print
        if (/-->$/) in_example = 0
        next
      }
    }
    {
      line = $0
      keep = 1
      while (match(line, /[ \t]?<!-- (option|harness):[a-z0-9-]+ -->/)) {
        tag = substr(line, RSTART, RLENGTH)
        name = tag
        sub(/^.*:/, "", name)
        sub(/ -->$/, "", name)
        if (index(tag ~ /option:/ ? modules : harness, "," name ",") == 0) keep = 0
        line = substr(line, 1, RSTART - 1) substr(line, RSTART + RLENGTH)
      }
      if (keep) print line
    }
    END { if (in_project) print_base() }
  '
}

install_ignore() {
  local line mode=644 existing="$scratch/existing-ignore"
  : > "$existing"
  if [ -f .gitignore ]; then
    cat .gitignore > "$existing"
    # GNU stat は -f を別の意味で受け付けて標準出力を汚すので、BSD が何も出さずに失敗する -c を先に試す
    mode="$(stat -c %a .gitignore 2>/dev/null || stat -f %Lp .gitignore)"
  fi
  : > "$scratch/missing-ignore"
  local added=0
  while IFS= read -r line || [ -n "$line" ]; do
    if [ "${line#!}" = "$line" ] && grep -Fx -- "$line" "$scratch/missing-ignore" >/dev/null; then continue; fi
    # 否定ルールは後ろにある行にしか効かないので、行を足したあとは既にある否定ルールも続けて足し直す
    if { [ "$added" -eq 1 ] && [ "${line#!}" != "$line" ]; } || ! grep -Fx -- "$line" "$existing" >/dev/null; then
      printf '%s\n' "$line" >> "$scratch/missing-ignore"
      added=1
    fi
  done < "$scratch/content"
  [ -s "$scratch/missing-ignore" ] || return 0
  if [ -s "$existing" ] && [ -n "$(tail -c 1 "$existing")" ]; then printf '\n' >> "$existing"; fi
  printf '# dot-agent\n' >> "$existing"
  cat "$scratch/missing-ignore" >> "$existing"
  write_file "$existing" .gitignore "$mode"
}

install_file() {
  local from="$1" to="$1" policy="$2" tree_mode="$3" file_mode=644
  local next current= old= candidate content="$scratch/content"
  [ "$tree_mode" != 100755 ] || file_mode=755
  case "$from" in
    LICENSE) to=.agents/LICENSE.dot-agent ;;
    init/insights.md) to=docs/knowledge/insights.md ;;
    init/gitignore) to=.gitignore ;;
  esac
  manifest_path "$to" || die "配布先にできないパス: $to"
  printf '%s\0' "$to" >> "$scratch/selected"
  if ! safe_path "$to"; then conflict "$to"; return; fi
  if [ "$policy" = seed ] && [ -f "$to" ]; then return; fi

  source_content "$from" > "$content"
  case "$to" in
    .gitignore) install_ignore; return ;;
    *.md)
      if [ "$to" = AGENTS.md ] || grep -E '<!-- (option|harness):' "$content" >/dev/null; then
        filter_markdown "$to" < "$content" > "$scratch/markdown"
        content="$scratch/markdown"
      fi
      ;;
  esac
  if [ "$policy" = seed ]; then write_file "$content" "$to" "$file_mode"; return; fi

  next="$(digest "$content")"
  old="$(jq -r --arg path "$to" '.files[$path] // ""' <<< "$previous")"
  if [ -f "$to" ]; then current="$(digest "$to")"; fi
  if [ "$update" -eq 1 ] && [ -n "$old" ] && [ ! -e "$to" ]; then
    # 利用者が消したファイルは作り直さない(不要だと判断した設定を勝手に戻さないため)
    printf '%s\0' "$to" >> "$scratch/deleted"
    return
  fi
  if [ "$current" = "$next" ]; then
    :
  elif [ ! -f "$to" ] || { [ "$update" -eq 1 ] && [ "$current" = "$old" ]; }; then
    write_file "$content" "$to" "$file_mode"
  elif [ "$update" -eq 1 ] && [ "$next" = "$old" ]; then
    return
  else
    candidate="$to.dot-agent.new"
    if ! manifest_path "$candidate"; then
      conflict "$to"
      return
    fi
    if safe_path "$candidate"; then write_file "$content" "$candidate" "$file_mode"; fi
    conflict "$candidate (対象: $to)"
    return
  fi
  printf '%s\0%s\0' "$to" "$next" >> "$scratch/hashes"
}

: > "$scratch/selected"
: > "$scratch/hashes"
: > "$scratch/deleted"
source_content init/manifest.txt > "$scratch/manifest"
printf '導入先 %s (マージ先 %s / ハーネス %s / 追加モジュール %s)\n' "$target" "$base" "$harness,other" "${modules:-なし}"
while IFS=$'\t' read -r group path policy extra || [ -n "$group" ]; do
  case "$group" in
    ''|\#*) continue ;;
    core) ;;
    product) [ "$modules" = product ] || continue ;;
    harness:claude|harness:codex|harness:agy) [[ ",$harness," == *,"${group#harness:}",* ]] || continue ;;
    *) die "manifest の不明なグループ: $group" ;;
  esac
  [ -n "$path" ] && [ -z "$extra" ] && manifest_path "$path" || die "manifest の不正なパス: $path"
  case "$policy" in ''|seed) ;; *) die "manifest の不明な指定: $policy" ;; esac
  entry="$(source_git ls-tree "$source_commit" -- "$path")"
  case "${entry%% *}" in
    040000)
      source_git ls-tree -r -z "$source_commit" -- "$path/" > "$scratch/tracked"
      while IFS= read -r -d '' entry; do
        case "${entry%% *}" in
          100644|100755) install_file "${entry#*$'\t'}" "$policy" "${entry%% *}" ;;
        esac
      done < "$scratch/tracked"
      ;;
    100644|100755) install_file "$path" "$policy" "${entry%% *}" ;;
    120000) ;;
    *) die "manifest のパスがコピー元にありません: $path" ;;
  esac
done < "$scratch/manifest"

jq -Rrs --argjson old "$previous" '
  split("\u0000") as $selected | ($old.files | keys) - $selected | .[]
' "$scratch/selected" > "$scratch/unselected"
if [ "$update" -eq 1 ]; then
  if [ -s "$scratch/deleted" ]; then
    printf '利用者が削除したファイル(作り直しません)\n'
    tr '\0' '\n' < "$scratch/deleted" | sed 's/^/  /'
  fi
  unused=
  while IFS= read -r path; do
    if [ -e "$path" ] || [ -L "$path" ]; then unused="$unused  $path"$'\n'; fi
  done < "$scratch/unselected"
  if [ -n "$unused" ]; then if [ "$dry_run" -eq 1 ]; then
    printf '不要になったファイル(消しません。記録から外す予定)\n%s' "$unused"
  else
    printf '不要になったファイル(消していません。記録から外しました)\n%s' "$unused"
  fi; fi
fi
if [ "$record_safe" -eq 1 ]; then
  jq -RSs --argjson old "$previous" --arg source "$source_commit" --arg modules "$modules" \
    --arg harness "$harness" --arg base "$base" \
    --rawfile drop "$scratch/unselected" '
    split("\u0000") as $pairs |
    ($drop | split("\n") | map(select(length > 0))) as $dropped |
    ($old | .files |= with_entries(select(.key as $k | $dropped | index($k) | not))) as $old |
    {source: $source, modules: ($modules | split(",")), harness: ($harness | split(",")), base: $base,
     files: (reduce range(0; ($pairs | length) - 1; 2) as $i ($old.files; .[$pairs[$i]] = $pairs[$i+1]))}
  ' "$scratch/hashes" > "$scratch/record"
  if ! cmp -s "$scratch/record" "$record"; then write_file "$scratch/record" "$record" 644; fi
fi

sync_links() {
  local path result
  for path in .claude .agents .agents/harness .agents/skills .agents/agents \
    .agents/harness/claude-code.md .agents/harness/antigravity.md; do
    if [ -L "$path" ]; then conflict "$path (リンクの同期を見送り)"; return; fi
  done
  if [ "$dry_run" -eq 1 ]; then printf '  入口とリンクを同期予定\n'; return; fi
  # 導入時は既存リンクを付け替えない。通常の sync による旧形式の移行とは分ける。
  result=0
  LINK_AGENTS_ROOT="$target" LINK_AGENTS_KEEP_LINKS=1 /bin/bash "$src/tools/link-agents.sh" sync || result=$?
  case "$result" in
    0) ;;
    1) conflict "入口とリンク (上記の同期結果を確認)" ;;
    *) die "入口とリンクの同期に失敗しました (終了コード $result)" ;;
  esac
}

setup_issue() {
  local title='dot-agent のセットアップ' issues duplicate
  if [ "$issue" -eq 0 ]; then return; fi
  BASE_BRANCH="$base" HARNESSES="$harness,other" MODULES="${modules:-なし}" awk '
    function replace(line, token, value,    pos) {
      pos = index(line, token)
      return pos ? substr(line, 1, pos - 1) value substr(line, pos + length(token)) : line
    }
    {
      line = replace($0, "{{base}}", ENVIRON["BASE_BRANCH"])
      line = replace(line, "{{harness}}", ENVIRON["HARNESSES"])
      print replace(line, "{{modules}}", ENVIRON["MODULES"])
    }
  ' "$scratch/issue-template" > "$scratch/issue"
  if [ "$dry_run" -eq 1 ]; then
    printf '作成予定の issue %s\n' "$title"
  elif ! command -v gh >/dev/null; then
    printf 'gh が見つかりません。次の内容でセットアップ issue を作成してください。\n'
  elif ! git remote get-url origin >/dev/null 2>&1; then
    printf 'origin がありません。次の内容でセットアップ issue を作成してください。\n'
  else
    issues="$(env -u GH_REPO gh issue list --state open --search "\"$title\" in:title" --json title --limit 100)"
    duplicate="$(jq -r --arg title "$title" 'any(.[]; .title == $title)' <<< "$issues")"
    if [ "$duplicate" = true ]; then
      printf '既存のセットアップ issue を使います。\n'
    else
      env -u GH_REPO gh issue create --title "$title" --body-file "$scratch/issue"
    fi
    return
  fi
  cat "$scratch/issue"
}

sync_links
report_conflicts
if [ "$issue" -eq 1 ]; then source_content init/setup-issue.md > "$scratch/issue-template"; fi
setup_issue
if [ "$dry_run" -eq 0 ] && [ -d "$target/.githooks" ]; then
  hooks_path="$(git -C "$target" config --get core.hooksPath || true)"
  existing_hooks="$(find -L "$(git -C "$target" rev-parse --path-format=absolute --git-common-dir)/hooks" -maxdepth 1 -type f -perm -u+x ! -name '*.sample' 2>/dev/null | head -1 || true)"
  if [ -n "$hooks_path" ] && [ "$hooks_path" != .githooks ]; then
    printf '案内: core.hooksPath(%s)の hook から .githooks/pre-commit と .githooks/pre-push を呼ぶと、コミット・push 時の秘密情報の検査が有効になります。\n' "$hooks_path"
  elif [ -z "$hooks_path" ] && [ -n "$existing_hooks" ]; then
    printf '案内: .git/hooks/ の既存の hook から .githooks/pre-commit と .githooks/pre-push を呼ぶと、コミット・push 時の秘密情報の検査が有効になります(core.hooksPath を設定すると既存の hook が動かなくなります)。\n'
  elif [ -z "$hooks_path" ]; then
    printf '案内: コミット・push 時の秘密情報の検査は、対象で git config core.hooksPath .githooks を実行すると有効になります。\n'
  fi
fi
printf '次にセットアップ issue の項目を進めてください。\n'
exit "$status"
