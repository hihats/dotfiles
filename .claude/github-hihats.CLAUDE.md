# ~/github/hihats/ 配下の共通指示（Claude Code 専用。Codex はこのファイルを読まない）

## PR のコードレビューは Codex に出させ、Claude が確認ループを回す

- いつ: PR を作成した直後と、その PR のブランチを push するたび。ユーザーに頼まれなくても行う
- 前提: 作業ツリーがきれい（`git status --porcelain` が空）で、`HEAD` が PR の head（`gh pr view --json headRefOid -q .headRefOid`）と一致していること。違えば先に commit / push する。
  Codex は作業ツリーと merge-base を比べるので、未コミットの編集が指摘に混ざる（または pushed な欠陥を隠す）
- 比較先: PR の base（`gh pr view --json baseRefName -q .baseRefName`）。リポジトリの既定ブランチではない（スタック PR では親 PR の差分が混ざる）。
  `git fetch origin <base>` してから、リポジトリのルート（worktree 中はその worktree）で `codex review --base origin/<base>`。
  `--base` と独自プロンプトは排他。出力は `mktemp -d` 配下に保存して読む（`codex review` に `--json` / `-o` は無い）
- `--trust` は付けない。未信頼のリポジトリでもレビューは走り、読まれないのはプロジェクトの config と MCP だけ。
  `--trust` は将来のセッションにも残り、MCP を sandbox の外で動かし得るので、信頼を保存するかはユーザーに確認してから
- 確認: 指摘ごとにコード・再現・公式資料で検証し（claims.md）、妥当 / 見送りと理由を表で報告する。各ラウンドでユーザーの「進めて」を待つ（自走しない）
- 修正: 承認後にプランモード → 修正 → 1 コミット（Why）→ push → もう一度 `codex review`。新規指摘がゼロ、または残りが見送りだけになったら終了
- 記録: 指摘と対応（直した / 見送った理由）を 1 ラウンド 1 件で PR コメントに投稿する。投稿前にユーザーの確認を取る
- Codex の指摘が誤りなら根拠を添えて見送る。妥当と判断した指摘は、自分の設計が原因でもそう書く
