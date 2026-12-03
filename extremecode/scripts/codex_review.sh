#!/usr/bin/env bash
# Codex にテスト実行とコードレビューを行わせる。
#
# Usage: codex_review.sh <run_dir> <round> [workdir]
#   <run_dir>/review/round-<round>.md をレビュー指示として渡す。
#   git リポジトリ内ならネイティブの `codex exec review` を、
#   そうでなければ `codex exec --skip-git-repo-check` を使う。
#   最終メッセージは <run_dir>/review/round-<round>.result.md に保存し、標準出力にも出す。
#   トレース（stderr）はログファイルにのみ残す。
#
# 環境変数:
#   EXTREMECODE_CODEX_MODEL   既定: gpt-6.2-sol
#   EXTREMECODE_CODEX_EFFORT  既定: high
set -u

run_dir="${1:?run_dir required}"
round="${2:?round required}"
workdir="${3:-$PWD}"

instr="$run_dir/review/round-$round.md"
result="$run_dir/review/round-$round.result.md"
log="$run_dir/logs/review-round-$round.err"
mkdir -p "$run_dir/review" "$run_dir/logs"

if [ ! -f "$instr" ]; then
  echo "[codex_review] instruction file not found: $instr" >&2
  exit 2
fi

model="${EXTREMECODE_CODEX_MODEL:-gpt-6.2-sol}"
effort="${EXTREMECODE_CODEX_EFFORT:-high}"

cd "$workdir" || exit 2

start=$(date +%s)
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  mode="native: codex exec review"
  # 注意: `--uncommitted` とカスタム指示は併用できないため、対象範囲は指示文の中で指定する
  codex --approve-for-me --model "$model" -c model_reasoning_effort="$effort" \
    exec review -o "$result" - \
    < "$instr" > /dev/null 2> "$log"
else
  mode="fallback: codex exec"
  codex --approve-for-me --model "$model" -c model_reasoning_effort="$effort" \
    exec --skip-git-repo-check -o "$result" - \
    < "$instr" > /dev/null 2> "$log"
fi
code=$?
elapsed=$(( $(date +%s) - start ))

echo "=== codex review round $round | $mode | exit=$code | ${elapsed}s ==="
if [ -s "$result" ]; then
  cat "$result"
else
  echo "(no final message; stderr tail follows)"
  tail -n 30 "$log"
fi
exit $code
