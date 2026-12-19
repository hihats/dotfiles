# ~/github/hihats/ 配下の共通指示（Claude Code 専用。Codex はこのファイルを読まない）

## PR のコードレビューは Codex に出させ、Claude が確認ループを回す

- いつ: PR を作成した直後と、その PR のブランチを push するたび。ユーザーに頼まれなくても行う
- 対象 PR: PR は **URL** で持ち回る。作成直後は `gh pr create` が出力した URL。
  push 後は、push 先を起点に解決する: push 先リポジトリ `P` は push に使ったリモートの `git remote get-url --push <リモート>` の `owner/repo`、
  push 先ブランチ `H` は push の refspec の右側（`HEAD:review/topic` なら `review/topic`。無指定なら現在のブランチ）。
  `gh pr list --repo P --head H --state open --json url,baseRefName,headRepositoryOwner` で探し、
  `gh repo view P --json parent -q '.parent | select(. != null) | "\(.owner.login)/\(.name)"'` が返れば（fork）その親でも `--repo <親>` で探す。
  候補は `headRepositoryOwner.login` が `P` の owner と一致するものに絞る（`--head` はブランチ名だけで絞るので、別 fork の同名ブランチが混ざる）。
  候補が複数（同じ head で base が違う PR）ならユーザーに聞く。以後の `gh pr view` には URL を渡す。
  `--repo` と `P` を毎回明示するのは、`gh` の暗黙のリポジトリが `GH_REPO` や既定リポジトリの設定で別を指し得るため。
  fetch URL が upstream で pushurl が fork の構成があるので、`P` は `--push` で取る。
  番号や引数なしの `gh pr view` は `gh` の既定リポジトリや現在のブランチに依存するので、fork PR で取り違え得る
- 前提: 作業ツリーがきれい（`git status --porcelain` が空）で、`HEAD` が PR の head（`gh pr view <PR URL> --json headRefOid -q .headRefOid`）と一致していること。
  違えば止めて状態を報告し、どうするかをユーザーに聞く（前提の確認は読み取りだけ。無関係な編集を PR に載せない）。
  Codex は作業ツリーと merge-base を比べるので、未コミットの編集が指摘に混ざる（または pushed な欠陥を隠す）
- 比較先: PR の base（`gh pr view <PR URL> --json baseRefName -q .baseRefName`）。リポジトリの既定ブランチではない（スタック PR では親 PR の差分が混ざる）。
  target は PR URL の `owner/repo`。fetch 元は、`git remote get-url <リモート>`（fetch URL。`--push` ではない）がその `owner/repo` を指すリモートがあればその名前
  （`git remote -v` は push URL の行も出すが、`git fetch` が使うのは fetch URL）、
  無ければ `gh repo view <owner/repo> --json sshUrl,url` のうち `origin` と同じプロトコル（`git@` か `https://`）の URL
  （Web URL からの HTTPS 固定だと、SSH のみで使っている私有リポジトリで fetch が失敗する）。
  worktree 固有の専用 ref に取って SHA を固定し、リポジトリのルート（worktree 中はその worktree）で、1 本の `&&` 連結で実行する:
  `git fetch <fetch元> "+refs/heads/${B}:refs/worktree/codex-review/base" && BASE=$(git rev-parse refs/worktree/codex-review/base) && codex review --base "$BASE" >"$out" 2>&1`。
  再実行も同じ `$BASE` を使う。
  `&&` で連結するのは、fetch の失敗で機械的に止めるため。Codex は無い ref を渡されると自分で `origin/<base>` に切り替えて続行するので、結果だけ見ても失敗に気づけない（実際に起きた）。
  変数を `${B}` と囲むのは、Bash ツールが zsh で、`"$B:refs/..."` の `:r` が修飾子に解釈されて `masterefs/...` になるため（実際に起きた）。
  `origin` の同名ブランチを使わないのは、fork PR では `origin` が fork で、古い同名ブランチがあると違う diff を見るため。
  `refs/heads/` を付けるのは、ブランチ名だけだと同名のタグが取れるため（再現済み）。
  `FETCH_HEAD` を使わないのは、他のシェルや IDE の fetch で上書きされるため。`refs/worktree/` に置くのは、それ以外の `refs/` 配下が worktree 間で共有され、
  別 worktree の別 PR のレビューに上書きされるため（git worktree の文書）。専用 ref は次回 `+` 付きの fetch で上書きされるので消さなくてよい。
  `--base` と独自プロンプトは排他。`--json` / `-o` は無い
- 出力: `codex review … >"$out" 2>&1; echo $?` のように stdout と stderr を `mktemp -d` 配下の 1 ファイルに保存し、exit status も記録する（進行ログは stderr に出る）。
  ただし base が解決できなくても exit は 0 で、stdout は「Review blocked …」の 1 行になるので、終了コードだけで成否を判断しない。
  末尾に findings が無く blocked / `code-mode host` 等のエラーだけなら、同じコマンドを 1 回だけ再実行し、2 回目も同じならユーザーに報告する。
  実行中に `brew upgrade` で Codex が入れ替わるとこの状態になる（2026-12-20 に 0.177.4 → 0.179.0 で発生）
- `--trust` は付けない。未信頼のリポジトリでもレビューは走り、読まれないのはプロジェクトの config と MCP だけ。
  `--trust` は将来のセッションにも残り、MCP を sandbox の外で動かし得るので、信頼を保存するかはユーザーに確認してから
- 確認: 指摘ごとにコード・再現・公式資料で検証し（claims.md）、妥当 / 見送りと理由を表で報告する。各ラウンドでユーザーの「進めて」を待つ（自走しない）
- 修正: 承認後にプランモード → 修正 → 1 コミット（Why）→ push → もう一度 `codex review`。
  妥当と判断した指摘が未解決で残っておらず、新規指摘も無い（残りは見送りだけ）になったら終了。直したつもりの指摘が同じ内容で再出したら未解決として扱う
- 記録: 指摘と対応（直した / 見送った理由）を 1 ラウンド 1 件で PR コメントに投稿する。投稿前にユーザーの確認を取る
- Codex の指摘が誤りなら根拠を添えて見送る。妥当と判断した指摘は、自分の設計が原因でもそう書く
