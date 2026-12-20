#!/usr/bin/env bash
# Claude Code の PreToolUse フック(Bash)。Bash は包括許可にしているため、critical なコマンド
# (秘密情報に触れる・push とマージ・データを外部へ送る)だけ ask を返す。auto モードでは秘密情報だけを見る。デプロイや削除は止めない
# (調査からデプロイ・検証まで一気に進め、後から確認する運用のため)。
# 前置一致の権限ルールでは `git -C <dir> push`・`cat .env`・`curl -d` を拾えないので文字列で判定する。
set -u

ask() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse",
    permissionDecision: "ask", permissionDecisionReason: $r}}'
  exit 0
}

input=$(cat)
command=$(printf '%s' "$input" | jq -er '.tool_input.command' 2>/dev/null) ||
  ask "フックの入力を解析できないため確認します"

b='(^|[^A-Za-z0-9_.])'   # 直前の境界(process.env.X の .env を秘密情報と誤認しないため . も含める)
e='([^A-Za-z0-9_]|$)'    # 直後の境界
d='([/[:space:]"'"'"']|$)' # ディレクトリ名の直後(末尾の / が無い指定も拾う)
secret="$b\\.env$e|\\.(pem|key)$e|credentials[^[:space:]/]*\\.json"
secret="$secret|(^|/)secrets$d|\\.ssh$d|\\.aws$d|\\.gnupg$d|\\.config/gcloud$d|\\.kube$d|\\.config/gh$d"
secret="$secret|\\.docker/config\\.json|\\.netrc|Keychains|\\.credentials\\.json|\\.npmrc|\\.pypirc|\\.git-credentials"
# .env.example は変数名だけを git 管理するひな形なので、その名前だけを取り除いてから判定する
# (直後が空白・引用符・区切り記号・行末のときだけ。.env.example.bak や .env.example$x は取り除かない)
scan=$(printf '%s' "$command" | sed -E 's/\.env\.example([[:space:]"'"'"';|&)<>]|$)/\1/g')
if printf '%s' "$scan" | grep -Eq -- "$secret"; then
  ask "秘密情報に触れる可能性のあるコマンドです"
fi

# auto モードでは分類器が push・PR・データの持ち出しを判断する(秘密情報を含む push や別リポジトリへの PR は止める)。
# ここで ask を返すと分類器より優先されて毎回確認が出るため、auto のときは以降の判定をしない
mode=$(printf '%s' "$input" | jq -r '.permission_mode // empty' 2>/dev/null)
[ "$mode" != auto ] || exit 0

# 改行継続を結合し、連結(; && || | 改行)とサブシェルの括弧でコマンドを区切る。
# sed の置換で改行を作らない(BSD sed では \n が改行にならないため awk を使う)
segments=$(printf '%s\n' "$command" | awk '
  { line = line $0 "\n" }
  END {
    gsub(/\\\n/, " ", line)
    gsub(/&&|\|\||;|\||\(|\)/, "\n", line)
    printf "%s", line
  }')

reason=""
while IFS= read -r seg; do
  # 先頭の空白と環境変数の代入(VAR=value)を除く
  # (sed のラベルによるループは BSD と GNU で書き方が違うため bash で繰り返す)
  seg="${seg#"${seg%%[![:space:]]*}"}"
  while [[ "$seg" =~ ^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+(.*)$ ]]; do
    seg="${BASH_REMATCH[1]}"
  done
  if printf '%s' "$seg" | grep -Eq '^git([[:space:]].*)?[[:space:]]push([[:space:]]|$)'; then
    reason="git push"; break
  fi
  if printf '%s' "$seg" | grep -Eq '^gh([[:space:]].*)?[[:space:]]pr[[:space:]]+merge([[:space:]]|$)'; then
    reason="PR のマージ"; break
  fi
  if printf '%s' "$seg" | grep -Eq '^curl[[:space:]]' &&
     printf '%s' "$seg" | grep -Eq '[[:space:]](-[A-Za-z]*[dFT]|--data|--form|--upload-file|--json)|[[:space:]](-X|--request)[[:space:]=]*(POST|PUT|PATCH)'; then
    reason="curl によるデータ送信"; break
  fi
  if printf '%s' "$seg" | grep -Eq '^wget[[:space:]].*--(post|body)-(data|file)'; then
    reason="wget によるデータ送信"; break
  fi
  if printf '%s' "$seg" | grep -Eq '^sftp([[:space:]]|$)'; then
    reason="sftp による転送"; break
  fi
  if printf '%s' "$seg" | grep -Eq '^(scp|rsync)[[:space:]]' &&
     printf '%s' "$seg" | grep -Eq '[[:space:]]([A-Za-z0-9._-]+@)?[A-Za-z0-9.-]+:'; then
    reason="リモートホストへの転送"; break
  fi
done <<EOF
$segments
EOF

[ -z "$reason" ] || ask "critical な操作です: $reason"
exit 0
