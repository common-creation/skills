---
name: delegate-deepseek
description: タスクを DeepSeek（deepseek-v4.1-flash:1214）へ移譲する。専用 wrapper `/opt/bin/ollama-claude`（Claude Code を Ollama Cloud の Anthropic 互換エンドポイントへ接続し、既定で deepseek-v4.1-flash:1214 を使う）を `claude -p` 相当として実行し、調査・質問・コード実装・修正などを委譲して結果を受け取る。ユーザーが「delegate-deepseek」「/delegate-deepseek」「DeepSeekに任せて」「DeepSeekに移譲して」「deepseekでやって」「Ollamaのモデルに投げて」などと言ったとき、または Claude の利用枠を節約するためにタスクを DeepSeek へ委譲したい意図が見えるときに使う。
---

# delegate-deepseek

タスクを DeepSeek（`deepseek-v4.1-flash:1214`）へ移譲するスキル。
委譲先は `/opt/bin/ollama-claude` で、中身は Claude Code そのものである（接続先とモデルだけが違う）。
そのため `claude -p` のオプションがそのまま使え、委譲先も Read / Edit / Bash などのツールを使って自律的に作業する。

あなた（メインエージェント）の役割は、依頼を自己完結したプロンプトにまとめ、委譲し、結果を確かめてユーザーに報告することである。

## wrapper の挙動（検証済み）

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

これらはスクリプトが吸収している。基本的にスクリプトだけを使えばよい。

## 実行方法

```bash
~/.claude/skills/delegate-deepseek/scripts/delegate.sh <read|write> <prompt_file> [workdir]
```

| 引数 / 環境変数 | 説明 |
|---|---|
| `read` | 読み取り専用（`plan`）。調査・コードレビュー・質問・設計相談に使う。 |
| `write` | 実装用（`acceptEdits` + Bash 許可）。ファイル編集とコマンド実行を伴うタスクに使う。 |
| `<prompt_file>` | 依頼内容を書いたファイル。stdin で渡される。 |
| `[workdir]` | 委譲先の作業ディレクトリ（既定: カレント）。 |
| `DS_RESUME=<session_id>` | 前回のセッションを継続する。 |
| `DS_EXTRA_ARGS="..."` | `claude -p` への追加引数（例: `--add-dir /other/dir`）。 |
| `MODEL=...` | モデルを上書きする（通常は不要）。 |
| `EFFORT=...` | 推論の努力度（low|high|max、既定: high）を上書きする（通常は不要）。 |

出力:

- stdout: 委譲先の最終応答だけ
- stderr: `[delegate] exit=0 is_error=false subtype=success turns=4 denials=0 session_id=... json=...` の 1 行要約
- `<prompt_file>.result.json`: JSON 結果の全体（`permission_denials` の詳細など）
- `<prompt_file>.err`: wrapper の stderr（警告類）

## 手順

1. **前提を確認する。** `/opt/bin/ollama-claude` が実行できることはスクリプトが確認する。失敗したらユーザーに伝えて止まる。
2. **作業用ディレクトリを作る。** プロンプトや結果を対象リポジトリに混ぜないため、リポジトリの外に作る。スクラッチパッドが与えられていればその配下を使う。
   ```bash
   DS_DIR="${TMPDIR:-/tmp}/delegate-deepseek/$(date +%Y%m%d-%H%M%S)"
   mkdir -p "$DS_DIR"
   ```
3. **プロンプトを書く。** 委譲先はこの会話を見ていない。`$DS_DIR/task.md` に自己完結した依頼を書く（下記「プロンプトの書き方」）。
4. **委譲する。** 変更を伴うかどうかで `read` / `write` を選ぶ。
   ```bash
   ~/.claude/skills/delegate-deepseek/scripts/delegate.sh write "$DS_DIR/task.md" /path/to/project
   ```
   数分以上かかりそうなタスクは Bash ツールの `run_in_background` で実行し、完了通知を待つ。Bash ツールのタイムアウトを延ばす場合は最大 600000ms。
5. **結果を確かめる。** 委譲先の報告を鵜呑みにしない。
   - stderr の要約で `is_error=false` と `denials=0` を確認する。`denials` が 1 以上なら、必要な操作が拒否されている。`result.json` の `permission_denials` を見て、モードや `DS_EXTRA_ARGS` を見直す。
   - `write` の場合は `git status` / `git diff --stat` で変更範囲を確かめ、ビルド・型チェック・テストが通るかを自分でも確認する。指示外の変更がないかも見る。
6. **必要なら追加指示を出す。** 不足や誤りがあれば、修正内容を `$DS_DIR/fix-1.md` に書き、`DS_RESUME=<session_id>` を付けて同じセッションで再依頼する。
   ```bash
   DS_RESUME=<session_id> ~/.claude/skills/delegate-deepseek/scripts/delegate.sh write "$DS_DIR/fix-1.md" /path/to/project
   ```
   同じ誤りを 2〜3 回繰り返す場合は、委譲を打ち切ってユーザーに状況を報告し、方針を相談する。
7. **ユーザーに報告する。** 委譲先の応答と、自分で確認した結果（変更ファイル、テスト結果、未解決の点）を簡潔にまとめる。

## プロンプトの書き方

委譲先は会話の文脈を持たないので、次を必ず含める。

- **目的**: 何のための作業か
- **対象**: 作業ディレクトリ、関係するファイルやディレクトリのパス
- **やること**: 具体的な依頼内容。仕様・入出力・エッジケース
- **やらないこと**: スコープ外の作業、触ってはいけないファイル
- **完了条件**: 実行すべきビルド・テストコマンドと、それが通ること
- **報告形式**: 何を報告してほしいか（例: 変更したファイル一覧、実行したコマンドと結果、判断した点、未解決の問題）

例:

```markdown
# タスク
/path/to/project の src/date.ts にある formatDate() が、タイムゾーンを考慮せず UTC で日付を返すバグを修正してください。

## 仕様
- 引数の Date をローカルタイムゾーン（TZ 環境変数に従う）で YYYY-MM-DD に整形する
- 既存の公開 API（関数名・引数）は変えない

## やらないこと
- src/date.ts と test/date.test.ts 以外は変更しない
- 依存パッケージを追加しない

## 完了条件
- `npm test -- date` が通ること
- `npx tsc --noEmit` でエラーがないこと

## 報告
変更したファイル、実行したコマンドとその結果、判断した点を簡潔に報告してください。
```

## 注意

- 委譲先は Claude より能力が劣る可能性がある。大きな依頼は、独立して検証できる小さなタスクに分けて順に委譲する。
- 同じファイルを触るタスクを並列で委譲しない（競合する）。
- 秘密情報（API キー、トークンなど）をプロンプトに書かない。プロンプトは Ollama Cloud に送られる。Ollama Cloud はZDRが適用されているが、秘密情報を送らないのは基本的なセキュリティ対策である。
- 委譲先の作業結果の正しさに責任を持つのはあなたである。確認せずに「完了」と報告しない。
