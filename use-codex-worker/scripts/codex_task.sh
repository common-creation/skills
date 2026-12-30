#!/usr/bin/env bash
# Codex CLI（GPT-6.3 Astra）に 1 タスクを委譲して実行する（ワーカー）。
#
# Usage: codex_task.sh <run_dir> <task_id> [workdir]
#   <run_dir>/tasks/<task_id>.md をプロンプトとして渡す。
#   最終メッセージは <run_dir>/logs/<task_id>.out、トレース（stderr）は <run_dir>/logs/<task_id>.err に保存し、
#   標準出力には終了コードと最終応答のみを出す（メインエージェントのトークン節約のため）。
#
# 環境変数:
#   EXTREMECODE_WORKER_MODEL       既定: gpt-6.3-astra
#   EXTREMECODE_WORKER_EFFORT      既定: low。high は extremecode の SKILL.md「モデルと effort の選択」の基準に当たるタスクだけ
#                                  （作業量や手順の多さでは上げない）
#   EXTREMECODE_WORKER_READONLY    1 なら読み取り専用（調査用）。read-only サンドボックス + 承認なしで、書き込みは確実に失敗する
#   EXTREMECODE_WORKER_EXTRA_ARGS  exec サブコマンドへの追加引数（例: "--trust"）
set -u

run_dir="${1:?run_dir required}"
task_id="${2:?task_id required}"
workdir="${3:-$PWD}"

prompt_file="$run_dir/tasks/$task_id.md"
log_dir="$run_dir/logs"
mkdir -p "$log_dir"

if [ ! -f "$prompt_file" ]; then
  echo "[codex_task] prompt file not found: $prompt_file" >&2
  exit 2
fi

model="${EXTREMECODE_WORKER_MODEL:-gpt-6.3-astra}"
effort="${EXTREMECODE_WORKER_EFFORT:-low}"
# shellcheck disable=SC2206
extra=(${EXTREMECODE_WORKER_EXTRA_ARGS:-})

if [ "${EXTREMECODE_WORKER_READONLY:-0}" = "1" ]; then
  # --approve-for-me や config の approvals_reviewer があると書き込みが自動で昇格承認されるため、
  # approval_policy=never で昇格そのものを禁止する
  perm=(-s read-only -c approval_policy=never)
  mode="read-only"
else
  perm=(--approve-for-me)
  mode="workspace-write"
fi

cd "$workdir" || exit 2

start=$(date +%s)
codex "${perm[@]}" --model "$model" -c model_reasoning_effort="$effort" \
  exec --skip-git-repo-check "${extra[@]}" -o "$log_dir/$task_id.out" - \
  < "$prompt_file" > /dev/null 2> "$log_dir/$task_id.err"
code=$?
elapsed=$(( $(date +%s) - start ))

echo "=== codex task: $task_id | $model/$effort | $mode | exit=$code | ${elapsed}s ==="
echo "--- final response ---"
if [ -s "$log_dir/$task_id.out" ]; then
  cat "$log_dir/$task_id.out"
  echo
else
  echo "(no final message; stderr tail follows)"
  tail -n 30 "$log_dir/$task_id.err"
fi
exit $code
