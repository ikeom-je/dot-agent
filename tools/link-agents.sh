#!/usr/bin/env bash
# 正本 .agents/skills/<name>/ と .agents/agents/<name>.md を、Claude Code が読む .claude/ 配下へ相対シンボリックリンクで出す。
# 使い方: tools/link-agents.sh check   … 過不足・リンク先違いを一覧にして終了コード 1
#         tools/link-agents.sh sync    … リンクを作り直し、正本の無いリンクを消す(リンクでない実体は消さずに 1)
#         どちらも CLAUDE.md・GEMINI.md が AGENTS.md へのリンクかを検査する
set -u

usage() { echo "usage: $0 check|sync" >&2; exit 2; }
[ $# -eq 1 ] || usage
mode="$1"
case "$mode" in check|sync) ;; *) usage ;; esac

root="${LINK_AGENTS_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null)}"
[ -n "$root" ] && [ -d "$root" ] || { echo "error: リポジトリのルートが分かりません" >&2; exit 2; }
cd "$root" || exit 2

problems=0
report() { echo "$1: $2"; problems=1; }

# <link> <target>: 期待どおりのリンクにする(check では報告だけ)
ensure() {
  local link="$1" target="$2"
  if [ -L "$link" ]; then
    [ "$(readlink "$link")" = "$target" ] && return
    case "$(readlink "$link")" in
      ../../.agents/*|AGENTS.md) ;;
      *) report "正本と同名の管理外リンクがある(どちらを使うか決めて片方を消す)" "$link"; return ;;
    esac
    if [ "$mode" = sync ]; then
      /bin/rm "$link" && ln -s "$target" "$link" || report "リンクを作り直せない" "$link"
      return
    fi
    report "リンク先が違う" "$link"
  elif [ -e "$link" ]; then
    return
  elif [ "$mode" = sync ]; then
    mkdir -p "$(dirname "$link")" 2>/dev/null && ln -s "$target" "$link" 2>/dev/null || report "リンクを作れない" "$link"
  else
    report "リンクが無い" "$link"
  fi
}

# <dir>: .agents/ を指す管理リンクのうち、名前に対応する正本を指していないものを片付ける。管理外のリンク・実体は扱わない
prune() {
  local dir="$1" entry name expected
  [ -d "$dir" ] || return 0
  for entry in "$dir"/*; do
    [ -L "$entry" ] || continue
    case "$(readlink "$entry")" in ../../.agents/*) ;; *) continue ;; esac
    name="$(basename "$entry")"
    case "$dir" in
      .claude/skills) expected="../../.agents/skills/$name"; [ -f ".agents/skills/$name/SKILL.md" ] || expected= ;;
      *) expected="../../.agents/agents/$name"; case "$name" in *.md) [ -f ".agents/agents/$name" ] || expected= ;; *) expected= ;; esac ;;
    esac
    [ -n "$expected" ] && [ "$(readlink "$entry")" = "$expected" ] && continue
    if [ "$mode" = sync ]; then /bin/rm "$entry" || report "リンクを消せない" "$entry"; else report "正本に対応しないリンク" "$entry"; fi
  done
}

prune .claude/skills
prune .claude/agents
for skill in .agents/skills/*/; do
  [ -f "${skill}SKILL.md" ] || continue
  name="$(basename "$skill")"
  ensure ".claude/skills/$name" "../../.agents/skills/$name"
done
for agent in .agents/agents/*.md; do
  [ -f "$agent" ] || continue
  name="$(basename "$agent")"
  ensure ".claude/agents/$name" "../../.agents/agents/$name"
done

# CLAUDE.md・GEMINI.md は AGENTS.md の別名でなければならない(実体になると内容が分岐する)。AGENTS.md が無ければ問わない
if [ -f AGENTS.md ]; then
  for alias in CLAUDE.md GEMINI.md; do
    if [ -L "$alias" ] || [ ! -e "$alias" ]; then ensure "$alias" AGENTS.md; else report "AGENTS.md へのリンクでない" "$alias"; fi
  done
fi

# 実体は他の CLI から見えないので、正本の有無に関係なく報告する(sync でも消さない)
for entry in .claude/skills/* .claude/agents/*; do
  [ -e "$entry" ] && [ ! -L "$entry" ] || continue
  report "リンクでない実体がある(.agents/ に移して sync する)" "$entry"
done
exit "$problems"
