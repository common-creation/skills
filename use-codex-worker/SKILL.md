---
name: use-codex-worker
description: extremecodeスキルの実装ワーカーを、既定のClaude OpusからCodex CLI(GPT-6.3 Astra、effort low/high)に切り替える修飾スキル。extremecodeと同時に指定されたときだけ効果を持ち、単独では何も実行しない。ユーザーが「/extremecode /use-codex-worker」のように両方を指定したとき、または「extremecodeをCodexワーカーで」「extremecodeの実装もCodexにやらせて」などとextremecodeのワーカーにCodexを使うよう明示したときに使う。extremecodeだけが指定された場合や、Codexでのレビュー・質問だけを求められた場合には使わない。
---

# use-codex-worker

`extremecode` の**ワーカーだけ**を Codex CLI（GPT-6.3 Astra）に差し替える。
ワークフロー、タスク細分化の原則、レビュアー（Codex CLI / GPT-6.2 Sol）、最終照合、コミット、報告は `extremecode` のまま変えない。

- `extremecode` の本文をまだ読み込んでいなければ、Skill ツールで読み込んでから始める。
- `extremecode` を使う意図がユーザーの依頼から読み取れない場合は、このスキルは `extremecode` と同時に指定するものだと伝えて止まる。

## 読み替え表

`extremecode` の次の記述を読み替える。食い違う場合は、ワーカーに関する限りこちらを優先する。

| extremecode の記述 | 読み替え後 |
|---|---|
| ワーカーのモデル `opus` | `gpt-6.3-astra` |
| 既定の effort `medium` | `low` |
| 例外の effort `high` | `high`（`high` にする基準と `plan.md` への理由の記載は同じ） |
| Agent ツール（`general-purpose`）での起動 | `scripts/codex_task.sh`（下の「起動方法」） |
| Agent ツール（`Explore`）での調査 | `EXTREMECODE_WORKER_READONLY=1` を付けた `scripts/codex_task.sh` |
| 起動プロンプト | 不要。スクリプトが `$RUN_DIR/tasks/<task_id>.md` の中身をそのまま渡す |
| SendMessage での継続 | 使えない。プロンプトを直して再実行する |

ワーカーを Agent ツールで起動しない。Codex ワーカーが失敗しても、ユーザーの了承なしに Claude Opus へ切り替えない。

## 事前に知っておくべき挙動（検証済み）

| 項目 | 挙動 |
|---|---|
| ワーカーのモデル | `--model gpt-6.3-astra -c model_reasoning_effort=<low\|high>`。既定は `low`。 |
| ワーカーの権限 `--approve-for-me` | workspace-write サンドボックスで動き、ファイル編集もシェルコマンド（ビルド・型チェック・テスト）も実行できる。サンドボックス外への書き込みなどの昇格は自動審査される。 |
| 読み取り専用（調査用） | `-s read-only` だけでは、ユーザー設定の自動承認（`approvals_reviewer`）で書き込みが昇格承認されてしまう。**`-s read-only -c approval_policy=never` を併用すると書き込みが確実に失敗する。** |
| ワーカーの長いプロンプト | `codex exec -` で stdin から渡せる。クォートの事故を避けるため常にファイルをリダイレクトして渡す。 |
| ワーカーの並列実行 | 同じディレクトリで複数プロセスを同時に動かしても問題ない。ただし同じファイルを触ると競合する。 |

ラッパースクリプト `scripts/codex_task.sh <run_dir> <task_id> [workdir]` がこれらを吸収している。
パスは、このスキルのディレクトリ（`~/.claude/skills/use-codex-worker/`）からの相対パスである。

## 起動方法

### 調査（extremecode の Phase 2）

プロンプトを `$RUN_DIR/tasks/recon.md` に置き、`low` で実行する。read-only サンドボックスかつ承認なし（`approval_policy=never`）で動くので、安全に調査させられる。

```bash
EXTREMECODE_WORKER_READONLY=1 ~/.claude/skills/use-codex-worker/scripts/codex_task.sh "$RUN_DIR" recon "$PWD"
```

### 実装・修正（extremecode の Phase 4）

1 ウェーブ内のタスクは、Bash ツールの `run_in_background: true` で**同じ応答の中で一斉に**起動する。

```bash
~/.claude/skills/use-codex-worker/scripts/codex_task.sh "$RUN_DIR" T01 "$PWD"
```

`high` の基準に当たるタスクだけ、effort を上げる。

```bash
EXTREMECODE_WORKER_EFFORT=high ~/.claude/skills/use-codex-worker/scripts/codex_task.sh "$RUN_DIR" T03 "$PWD"
```

通知が来たら、スクリプトの出力（終了コードとワーカーの最終報告）だけを読む。詳細ログ `$RUN_DIR/logs/<id>.out` と `.err` は、問題があるときだけ開く。

## 失敗時の扱い

- 終了コードが 0 以外、または出力が空の場合は、`.err` の末尾を確認する。
- プロジェクトの trust が原因で失敗している場合は、そのリポジトリで一度 `codex` を対話起動して trust するようユーザーに頼む。ユーザーが了承した場合に限り、`EXTREMECODE_WORKER_EXTRA_ARGS="--trust"` を付けて再実行する（trust は保存され、以後も有効になる）。
- タスクの指示が原因の失敗や、同じタスクが 2 回失敗した場合の扱いは、`extremecode` の Phase 4 に従う。
