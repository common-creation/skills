#!/usr/bin/env bash
# DeepSeek（/opt/bin/ollama-claude 経由の Claude Code ハーネス）に 1 タスクを委譲する（extremecode のワーカー）。
#
# Usage: delegate.sh <read|write> <prompt_file> [workdir]
#   read  : 読み取り専用（--permission-mode plan）。調査・レビュー・質問用。ファイル変更やコマンド実行はできない
#   write : 実装用（--permission-mode acceptEdits + Bash 許可）。ファイル編集とシェルコマンド実行ができる
#
#   プロンプトは <prompt_file> を stdin で渡す（クォート事故防止）。
#   JSON 結果は <prompt_file>.result.json、stderr（警告類）は <prompt_file>.err に保存し、
#   標準出力には最終応答のみ、標準エラーには 1 行の要約（session_id など）を出す。
#
# 環境変数:
#   DS_RESUME      前回の session_id。指定すると同じセッションを継続する（追加指示・修正依頼用）
#   DS_EXTRA_ARGS  claude -p への追加引数（例: "--add-dir /path/to/other"）
#   MODEL          ollama-claude のモデル上書き（既定: deepseek-v4.1-flash:1214）
#   EFFORT         推論の努力度（low|high|max、既定: high）
#   WRAPPER_PATH   ollama-claude のパス（既定: /opt/bin/ollama-claude）
set -u

mode="${1:?mode (read|write) required}"
prompt_file="${2:?prompt_file required}"
workdir="${3:-$PWD}"

wrapper="${WRAPPER_PATH:-/opt/bin/ollama-claude}"
effort="${EFFORT:-high}"
if [ ! -x "$wrapper" ]; then
  echo "[delegate] wrapper not found or not executable: $wrapper" >&2
  exit 2
fi
if [ ! -f "$prompt_file" ]; then
  echo "[delegate] prompt file not found: $prompt_file" >&2
  exit 2
fi
if [ ! -d "$workdir" ]; then
  echo "[delegate] workdir not found: $workdir" >&2
  exit 2
fi

case "$mode" in
  read)  perm=(--permission-mode plan) ;;
  # acceptEdits だけでは -p モードで Bash が自動拒否されるため、Bash を明示的に許可する
  write) perm=(--permission-mode acceptEdits --allowedTools "Bash") ;;
  *) echo "[delegate] unknown mode: $mode (use read|write)" >&2; exit 2 ;;
esac

resume=()
if [ -n "${DS_RESUME:-}" ]; then
  resume=(--resume "$DS_RESUME")
fi

# shellcheck disable=SC2206
extra=(${DS_EXTRA_ARGS:-})

# 委譲先がさらに再委譲するのを防ぐ。コミットは extremecode のメインエージェントが行う
worker_note="あなたは別のエージェントからタスクを委譲されたワーカーです。extremecode や use-*-worker などのスキルで他のエージェントへ再委譲せず、自分で作業してください。コミットはしないでください。ユーザーへの質問はできないため、判断が必要な点は妥当な選択をして、最終報告にその判断を明記してください。"

prompt_abs="$(cd "$(dirname "$prompt_file")" && pwd)/$(basename "$prompt_file")"
result_json="$prompt_abs.result.json"
err_log="$prompt_abs.err"

cd "$workdir" || exit 2

"$wrapper" \
  --effort "$effort" \
  -p \
  --output-format json \
  --append-system-prompt "$worker_note" \
  "${perm[@]}" \
  ${resume[@]+"${resume[@]}"} \
  ${extra[@]+"${extra[@]}"} \
  < "$prompt_abs" > "$result_json" 2> "$err_log"
rc=$?

if ! jq -e . "$result_json" > /dev/null 2>&1; then
  echo "[delegate] exit=$rc: no JSON result. stderr tail:" >&2
  tail -n 20 "$err_log" >&2
  exit "${rc:-1}"
fi

jq -r '.result // ""' "$result_json"
jq -r --arg rc "$rc" --arg json "$result_json" \
  '"[delegate] exit=\($rc) is_error=\(.is_error) subtype=\(.subtype) turns=\(.num_turns) denials=\(.permission_denials | length) session_id=\(.session_id) json=\($json)"' \
  "$result_json" >&2

if [ "$(jq -r '.is_error' "$result_json")" = "true" ]; then
  exit 1
fi
exit "$rc"
