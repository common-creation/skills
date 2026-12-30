# プロンプトテンプレート

ワーカー（既定は Claude Opus、`use-codex-worker` 併用時は Codex / GPT-6.3 Astra）とレビュアー（Codex / GPT-6.2 Sol）に渡すプロンプトの雛形。`<...>` を埋めて使う。
実装・修正・調査のテンプレートは、どちらのワーカーでも共通である。
受け手はこの会話を見ていないので、必要な文脈はすべて書き込む。
英語でも日本語でもよいが、既存コードのコメントや命名の言語に合わせると出力が安定する。

## 目次
1. 調査（ワーカー, 読み取り専用）
2. 実装タスク（ワーカー）
3. 修正タスク（ワーカー）
4. レビュー（レビュアー）

---

## 1. 調査（ワーカー, 読み取り専用で起動する）

```markdown
# Task: Codebase reconnaissance (READ ONLY — do not edit any file)

## Goal
I am planning this change: <1〜3 行で変更内容>.
Map the parts of this repository relevant to that change.

## Report format (keep it under ~60 lines, bullet points only)
- Relevant files: path — one-line role
- Places that must change for the goal, with file:line
- Existing conventions to follow (naming, error handling, module layout)
- Where tests live, the test framework, and the exact commands to build / typecheck / lint / test
- Risks or ambiguities you noticed
```

## 2. 実装タスク（ワーカー）

```markdown
# Task <ID>: <短いタイトル>

## Context
<プロジェクトの概要と、この変更全体の目的を 2〜4 行で>

## What to do
<このタスクで実装する内容。振る舞いを具体的に。エッジケースとエラー時の挙動も書く>

## Files you own
- <path>（新規作成 / 編集）
You may READ any file, but EDIT only the files listed above.
Other tasks are editing other files in parallel right now; touching them causes conflicts.

## Interfaces (must match exactly — other tasks depend on these)
<関数シグネチャ、型定義、エクスポート名など。無ければ「None」>

## Conventions
<調査で分かった命名規則、エラー処理の流儀、参考にすべき既存ファイル>

## Constraints
- Other tasks run in parallel in the same working tree. You may run read-only checks (typecheck, lint, tests scoped to your files) to verify your work, but do NOT run commands that change shared state: installing dependencies, code generation, migrations, or formatters over the whole repo. The full build and test run is done by a separate reviewer.
- Do not add dependencies unless stated here. If one is required, edit the manifest file only (do not install) and say so in your report.
- Do not refactor unrelated code.

## Done when
- <受け入れ基準 1>
- <受け入れ基準 2>

## Final report (your last message — keep it short)
- Files changed: <list>
- Summary: <≤5 bullets>
- Concerns / assumptions: <anything the reviewer should double-check, or "none">
```

## 3. 修正タスク（ワーカー）

```markdown
# Fix task <F<round>-<n>>: <短いタイトル>

## Context
<変更全体の目的を 1〜2 行で>

## Review finding to fix (verbatim from the reviewer)
<Codex の指摘原文>

## Expected behavior after the fix
<修正後に満たすべき挙動。採否判断で補足したことがあればここに>

## Files you own
- <path>
EDIT only these files.

## Constraints
- Read related code carefully before editing. You may run read-only checks (typecheck, lint, scoped tests), but do NOT install dependencies, run code generation or migrations, or format the whole repo.
- Fix only this finding; do not change unrelated behavior.

## Final report (short)
- Files changed / what you changed / any remaining concern
```

## 4. レビュー（レビュアー）

```markdown
# Review request

You are the tester and reviewer for changes written by another agent.

## Scope
Review the uncommitted changes in this repository: `git diff HEAD` plus untracked files (`git status --short`).
<既存の未コミット変更でレビュー対象外にするものがあれば列挙>

## Specification
<spec.md の要点>

## Acceptance criteria
- <基準 1>
- <基準 2>

## Run these and report the results
1. <install コマンド（依存を追加した場合のみ）>
2. <build / typecheck コマンド>
3. <lint コマンド>
4. <test コマンド>
If a command fails, include the relevant part of the error output (not the whole log).

## What to look for
- Spec violations and unmet acceptance criteria
- Bugs, unhandled edge cases, error-handling gaps
- Inconsistencies between files written by different authors (mismatched names, types, imports)
- Security issues
Do not nitpick style unless it breaks project conventions in a way that matters.

## Output format
For each finding:
- [P0|P1|P2|P3] <file>:<line> — <problem> — <suggested fix>
Then list each command you ran with PASS/FAIL.
If there are no findings and every command passed, reply with exactly one line: NO_FINDINGS
```
