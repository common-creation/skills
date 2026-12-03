#!/usr/bin/env bash
# 最終品質チェック: Codex に verify-implementation スキルを実行させ、
# 未コミット変更が仕様（<run_dir>/spec.md）を満たしているかを照合する。
#
# Usage: codex_verify.sh <run_dir> <round> [workdir]
#   結果は <run_dir>/review/verify-<round>.result.md に保存し、標準出力にも出す。
#   最終行は "VERIFY_RESULT: PASS" または "VERIFY_RESULT: GAPS"。
#
# 終了コード:
#   0  Codex の実行が完了（PASS/GAPS の判定は出力の最終行で見る）
#   3  verify-implementation スキルが無い、または git リポジトリではないためスキップ
#   その他  Codex の実行エラー
#
# 環境変数:
#   EXTREMECODE_CODEX_MODEL   既定: gpt-6.2-sol
#   EXTREMECODE_CODEX_EFFORT  既定: high
set -u

run_dir="${1:?run_dir required}"
round="${2:?round required}"
workdir="${3:-$PWD}"

spec="$run_dir/spec.md"
result="$run_dir/review/verify-$round.result.md"
log="$run_dir/logs/verify-$round.err"
mkdir -p "$run_dir/review" "$run_dir/logs"

cd "$workdir" || exit 2

# Codex は ~/.agents/skills（およびプロジェクトの .agents/skills）からスキルを読み込む
skill_found=""
for d in "$HOME/.agents/skills/verify-implementation" "$workdir/.agents/skills/verify-implementation"; do
  [ -f "$d/SKILL.md" ] && skill_found="$d" && break
done
if [ -z "$skill_found" ]; then
  echo "=== codex verify round $round | SKIPPED: verify-implementation skill not found ==="
  exit 3
fi
if ! git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  echo "=== codex verify round $round | SKIPPED: not a git repository ==="
  exit 3
fi
if [ ! -f "$spec" ]; then
  echo "[codex_verify] spec file not found: $spec" >&2
  exit 2
fi

model="${EXTREMECODE_CODEX_MODEL:-gpt-6.2-sol}"
effort="${EXTREMECODE_CODEX_EFFORT:-high}"

prompt=$(cat <<EOF
\$verify-implementation を使って、このリポジトリの未コミット変更が仕様を満たしているか検証してください。

仕様・要求事項のファイル: $spec

この実行は非対話モードです。以下に従ってください。
- Planモード（EnterPlanMode）は使えません。スキルが定める結果レポートを、そのまま最終メッセージとして出力してください。
- ファイルは一切変更しないでください（検証のみ）。
- 最終メッセージの最後の行に、次のどちらか一行だけを出力してください。
  - すべての要件（暗黙の要件は除く）が「実装済み」の場合: VERIFY_RESULT: PASS
  - 「部分実装」または「未実装」が一つでもある場合: VERIFY_RESULT: GAPS
EOF
)

start=$(date +%s)
printf '%s\n' "$prompt" | codex --approve-for-me --model "$model" -c model_reasoning_effort="$effort" \
  exec --skip-git-repo-check -o "$result" - \
  > /dev/null 2> "$log"
code=$?
elapsed=$(( $(date +%s) - start ))

echo "=== codex verify round $round | skill: $skill_found | exit=$code | ${elapsed}s ==="
if [ -s "$result" ]; then
  cat "$result"
else
  echo "(no final message; stderr tail follows)"
  tail -n 30 "$log"
fi
exit $code
