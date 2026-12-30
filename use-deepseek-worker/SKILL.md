---
name: use-deepseek-worker
description: extremecodeスキルの実装ワーカーを、既定のClaude OpusからDeepSeek(deepseek-v4.1-flash:1214、専用wrapper `/opt/bin/ollama-claude` 経由)に切り替える修飾スキル。extremecodeと同時に指定されたときだけ効果を持ち、単独では何も実行しない。ユーザーが「/extremecode /use-deepseek-worker」のように両方を指定したとき、または「extremecodeをDeepSeekワーカーで」「extremecodeの実装をDeepSeekにやらせて」などとextremecodeのワーカーにDeepSeekを使うよう明示したときに使う。extremecodeだけが指定された場合には使わない。
---

# use-deepseek-worker

`extremecode` の**ワーカーだけ**を DeepSeek（`deepseek-v4.1-flash:1214`）に差し替える。
ワークフロー、タスク細分化の原則、レビュアー（Codex CLI / GPT-6.2 Sol）、最終照合、コミット、報告は `extremecode` のまま変えない。

- `extremecode` の本文をまだ読み込んでいなければ、Skill ツールで読み込んでから始める。
- `extremecode` を使う意図がユーザーの依頼から読み取れない場合は、このスキルは `extremecode` と同時に指定するものだと伝えて止まる。

## 読み替え表

`extremecode` の次の記述を読み替える。食い違う場合は、ワーカーに関する限りこちらを優先する。

| extremecode の記述 | 読み替え後 |
|---|---|
| ワーカーのモデル `opus` | `deepseek-v4.1-flash:1214` |
| 既定の effort `medium` | `high`（スクリプトの既定値） |
| 例外の effort `high` | `max`（`max` にする基準と `plan.md` への理由の記載は、`extremecode` の `high` と同じ） |
| Agent ツール（`general-purpose`）での起動 | `scripts/delegate.sh write`（下の「起動方法」） |
| Agent ツール（`Explore`）での調査 | `scripts/delegate.sh read` |
| 起動プロンプト | 不要。スクリプトがタスクファイルの中身をそのまま渡す |
| SendMessage での継続 | `DS_RESUME=<session_id>` を付けて再実行する |

ワーカーを Agent ツールで起動しない。DeepSeek ワーカーが失敗しても、ユーザーの了承なしに他のワーカーへ切り替えない。

## wrapper の挙動（検証済み）

委譲先は `/opt/bin/ollama-claude` で、中身は Claude Code そのものである（接続先とモデルだけが違う）。ワーカーは Read / Edit / Bash などのツールを使って自律的に作業する。

| 項目 | 挙動 |
|---|---|
| 中身 | `ANTHROPIC_BASE_URL=https://ollama.com` に切り替えて `exec claude --model $MODEL "$@"`。`MODEL` 環境変数でモデルを上書きできる。 |
| 出力 | stdout は応答本文だけ。connectors 無効・`unrecognized_model`・auto mode 課金などの警告は **stderr** に出るが、無害なので無視してよい。 |
| `--permission-mode plan` | 読み取り専用。ファイル変更もコマンド実行もせず、計画を返す。 |
| `--permission-mode acceptEdits` | ファイル編集はできるが、`-p` では **Bash が自動拒否される**（`permission_denials` に記録される）。 |
| `acceptEdits` + `--allowedTools Bash` | 編集もコマンド実行（ビルド・テスト）もできる。実装タスクはこれを使う。 |
| `--output-format json` | `result`, `is_error`, `num_turns`, `permission_denials`, `session_id` が取れる。`total_cost_usd` は Claude の単価で計算された値で、実際の課金額ではない。 |
| `--resume <session_id>` | 同じセッションを継続できる（文脈を保ったまま追加指示・修正依頼が出せる）。 |
| 設定の読み込み | ユーザーの `~/.claude/CLAUDE.md`、hooks、スキルが委譲先でも読み込まれる。 |
| stdin | 開いたままだと入力待ちになりうるので、プロンプトファイルを必ずリダイレクトする。 |

これらはスクリプトが吸収している。必ずスクリプト経由で起動する。

## 起動方法

```bash
~/.claude/skills/use-deepseek-worker/scripts/delegate.sh <read|write> <prompt_file> [workdir]
```

| 引数 / 環境変数 | 説明 |
|---|---|
| `read` | 読み取り専用（`plan`）。調査に使う。 |
| `write` | 実装用（`acceptEdits` + Bash 許可）。実装・修正タスクに使う。 |
| `<prompt_file>` | タスクファイル（`$RUN_DIR/tasks/<task_id>.md`）。stdin で渡される。 |
| `[workdir]` | ワーカーの作業ディレクトリ（既定: カレント）。 |
| `EFFORT=...` | 推論の努力度（`low` / `high` / `max`、既定: `high`）。 |
| `DS_RESUME=<session_id>` | 前回のセッションを継続する。 |
| `DS_EXTRA_ARGS="..."` | `claude -p` への追加引数（例: `--add-dir /other/dir`）。 |
| `MODEL=...` | モデルを上書きする（通常は不要）。 |

出力:

- stdout: ワーカーの最終報告だけ
- stderr: `[delegate] exit=0 is_error=false subtype=success turns=4 denials=0 session_id=... json=...` の 1 行要約
- `<prompt_file>.result.json`: JSON 結果の全体（`permission_denials` の詳細など）
- `<prompt_file>.err`: wrapper の stderr（警告類）

### 調査（extremecode の Phase 2）

```bash
~/.claude/skills/use-deepseek-worker/scripts/delegate.sh read "$RUN_DIR/tasks/recon.md" "$PWD"
```

### 実装・修正（extremecode の Phase 4）

1 ウェーブ内のタスクは、Bash ツールの `run_in_background: true` で**同じ応答の中で一斉に**起動する。

```bash
~/.claude/skills/use-deepseek-worker/scripts/delegate.sh write "$RUN_DIR/tasks/T01.md" "$PWD"
```

例外の基準に当たるタスクだけ、effort を上げる。

```bash
EFFORT=max ~/.claude/skills/use-deepseek-worker/scripts/delegate.sh write "$RUN_DIR/tasks/T03.md" "$PWD"
```

通知が来たら、スクリプトの出力（最終報告と 1 行要約）だけを読む。`.result.json` と `.err` は、問題があるときだけ開く。

## 失敗時の扱い

- 1 行要約で `is_error=false` と `denials=0` を確認する。`denials` が 1 以上なら、必要な操作が拒否されている。`.result.json` の `permission_denials` を見て、モードや `DS_EXTRA_ARGS` を見直す。
- wrapper が無い、または実行できない場合は、ユーザーに伝えて止まる。
- 不足や誤りの修正は、追加指示を `$RUN_DIR/tasks/<task_id>-fix1.md` に書き、`DS_RESUME=<session_id>` を付けて同じセッションで依頼できる。
- タスクの指示が原因の失敗や、同じタスクが 2 回失敗した場合の扱いは、`extremecode` の Phase 4 に従う。

## 注意

- DeepSeek は Claude より能力が劣る可能性がある。タスクは `extremecode` の基準の中でも小さめに分け、手順とインターフェースを具体的に書く。
- 秘密情報（API キー、トークンなど）をタスクファイルに書かない。内容は Ollama Cloud に送られる。Ollama Cloud は ZDR が適用されているが、秘密情報を送らないのは基本的なセキュリティ対策である。
