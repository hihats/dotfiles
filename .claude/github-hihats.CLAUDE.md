# ~/github/hihats/ 配下の共通指示（Claude Code 専用。Codex はこのファイルを読まない）

## PR のコードレビューは Codex に出させ、Claude が確認ループを回す

- いつ: PR を作成した直後と、その PR のブランチを push するたび。ユーザーに頼まれなくても行う
- 実行: リポジトリのルート（worktree 中はその worktree）で `codex review --base <既定ブランチ>`。
  既定ブランチは `git symbolic-ref --short refs/remotes/origin/HEAD`（無ければ `gh repo view --json defaultBranchRef -q .defaultBranchRef.name`）で解決し、`origin/` を除いて渡す。
  `--base` と独自プロンプトは排他。出力は `mktemp -d` 配下に保存して読む（`codex review` に `--json` / `-o` は無い）。
  Codex が未信頼のリポジトリでは `--trust` を付ける（trusted でないと config と MCP が読まれない）
- 確認: 指摘ごとにコード・再現・公式資料で検証し（claims.md）、妥当 / 見送りと理由を表で報告する。各ラウンドでユーザーの「進めて」を待つ（自走しない）
- 修正: 承認後にプランモード → 修正 → 1 コミット（Why）→ push → もう一度 `codex review`。新規指摘がゼロ、または残りが見送りだけになったら終了
- 記録: 指摘と対応（直した / 見送った理由）を 1 ラウンド 1 件で PR コメントに投稿する。投稿前にユーザーの確認を取る
- Codex の指摘が誤りなら根拠を添えて見送る。妥当と判断した指摘は、自分の設計が原因でもそう書く
