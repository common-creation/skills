#!/usr/bin/env bash
# Devin CLI (SWE-2.1) に 1 タスクを委譲して実行する。
#
# Usage: devin_task.sh <run_dir> <task_id> [workdir]
#   <run_dir>/tasks/<task_id>.md をプロンプトとして渡す。
#   ログは <run_dir>/logs/<task_id>.{out,err} に保存し、
#   標準出力には終了コードと Devin の最終応答のみを出す（メインエージェントのトークン節約のため）。
#
# 環境変数:
#   EXTREMECODE_DEVIN_MODEL       既定: swe-2-1-medium（Codex 指摘の修正タスクや難しいタスクでは swe-2-1-high を指定）
#   EXTREMECODE_DEVIN_EXTRA_ARGS  追加引数（例: "--respect-workspace-trust false"）
set -u

run_dir="${1:?run_dir required}"
task_id="${2:?task_id required}"
workdir="${3:-$PWD}"

prompt_file="$run_dir/tasks/$task_id.md"
log_dir="$run_dir/logs"
mkdir -p "$log_dir"

if [ ! -f "$prompt_file" ]; then
  echo "[devin_task] prompt file not found: $prompt_file" >&2
  exit 2
fi

model="${EXTREMECODE_DEVIN_MODEL:-swe-2-1-medium}"
# shellcheck disable=SC2206
extra=(${EXTREMECODE_DEVIN_EXTRA_ARGS:-})

cd "$workdir" || exit 2

start=$(date +%s)
devin --permission-mode accept-edits --model "$model" "${extra[@]}" \
  -p --prompt-file "$prompt_file" \
  < /dev/null > "$log_dir/$task_id.out" 2> "$log_dir/$task_id.err"
code=$?
elapsed=$(( $(date +%s) - start ))

echo "=== devin task: $task_id | exit=$code | ${elapsed}s ==="
# accept-edits ではシェル実行が拒否されるのは想定どおりなので、その警告以外の stderr だけ見せる
grep -v "rejected a tool call that requires confirmation" "$log_dir/$task_id.err" | tail -n 20
echo "--- final response ---"
cat "$log_dir/$task_id.out"
exit $code
