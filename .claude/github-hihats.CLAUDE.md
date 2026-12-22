# ~/github/hihats/ 配下の共通指示（Claude Code 専用。Codex はこのファイルを読まない）

> このファイルがあるため、配下の AGENTS-only リポジトリでは AGENTS.md が既定で読まれない（作業ディレクトリかその上に CLAUDE.md があると Claude Code は AGENTS.md を読まない）。
> そのリポジトリでは `@AGENTS.md` の 1 行だけの `CLAUDE.md` をリポジトリのルートに置く。無ければ作成を提案する。このファイルから import できないのは、import が書いた側のファイルからの相対で解決されるため

## PR のコードレビューは Codex に出させ、Claude が確認ループを回す

- いつ: PR を作成した直後と、その PR のブランチを push するたび。ユーザーに頼まれなくても行う
- 対象 PR: PR は **URL** で持ち回る。作成直後は `gh pr create` が出力した URL。以後の `gh pr view` には URL を渡す
  （番号や引数なしだと `gh` の既定リポジトリや現在のブランチに依存し、fork PR で取り違える）。
  URL を失ったとき（セッション再開など）だけ、次の 1 回で推定し、1 件に絞れなければユーザーに URL を聞く（「PR なし」とは判断しない）:
  push 先 `P` = push に使ったリモートの `git remote get-url --push <リモート>` を `HOST/OWNER/REPO` の形にしたもの
  （fetch URL が upstream で pushurl が fork の構成があるので `--push`）、
  push 先ブランチ `H` = 直前の push の `git push --porcelain` の `<to>` から `refs/heads/` を剥がしたもの（`refs/heads/` 以外の ref なら推定を諦めて聞く。
  push が無ければ現在のブランチ。`remote.<name>.push` や refspec で宛先は変わり得る）。
  `gh pr list --repo P --head H --state open -L 100 --json url,headRepositoryOwner` を `P` と、
  `gh repo view P --json parent -q '.parent | select(. != null) | "\(.owner.login)/\(.name)"'` が返す親（`HOST/` を付ける）で引き、
  `headRepositoryOwner.login` が `P` の owner と一致する候補が 1 件ならその URL を提案し、ユーザーの確認を得てから使う
  （`--head` はブランチ名だけで絞るので、別 fork の同名ブランチが混ざる。同じ head から親と兄弟 fork の両方に PR があると親の PR しか見つからず、
  head SHA が同じなので前提確認では見分けられない）。
  `--repo` を `HOST/` 込みで明示するのは、`gh` の暗黙のリポジトリが `GH_REPO` や `GH_HOST` で別を指し得るため。`-L 100` は既定 30 件のあとに絞ると漏れるため。
  fork ネットワークの親以外を target にした PR は見つからないので、その場合も聞く
- 前提: 作業ツリーがきれい（`git status --porcelain` が空）で、`HEAD` が PR の head（`gh pr view <PR URL> --json headRefOid -q .headRefOid`）と一致していること。
  違えば止めて状態を報告し、どうするかをユーザーに聞く（前提の確認は読み取りだけ。無関係な編集を PR に載せない）。
  Codex は作業ツリーと merge-base を比べるので、未コミットの編集が指摘に混ざる（または pushed な欠陥を隠す）
- 比較先: PR の base（`gh pr view <PR URL> --json baseRefName -q .baseRefName`）。リポジトリの既定ブランチではない（スタック PR では親 PR の差分が混ざる）。
  target は PR URL の `HOST/OWNER/REPO`。fetch 元は、`git remote get-url <リモート>`（fetch URL。`--push` ではない）がその `HOST/OWNER/REPO` を指すリモートがあればその名前
  （ホスト込みで照合するのは、GitHub.com と GHE の同名リポジトリを区別するため）
  （`git remote -v` は push URL の行も出すが、`git fetch` が使うのは fetch URL）、
  無ければ `gh repo view <HOST/OWNER/REPO> --json sshUrl,url` のうち `origin` と同じプロトコル（`git@` か `https://`）の URL
  （Web URL からの HTTPS 固定だと、SSH のみで使っている私有リポジトリで fetch が失敗する）。
  worktree 固有の専用 ref に取って SHA を固定し、リポジトリのルート（worktree 中はその worktree）で、1 本の `&&` 連結で実行する:
  `git fetch <fetch元> "+refs/heads/${B}:refs/worktree/codex-review/base" && BASE=$(git rev-parse refs/worktree/codex-review/base) && echo "BASE=$BASE" && codex review --base "$BASE" >"$out" 2>&1`。
  再実行も同じ SHA を使う。Bash ツールは呼び出し間で変数を保たないので、出力しておいた `BASE=` の値をそのまま渡す。
  `&&` で連結するのは、fetch の失敗で機械的に止めるため。Codex は無い ref を渡されると自分で `origin/<base>` に切り替えて続行するので、結果だけ見ても失敗に気づけない（実際に起きた）。
  変数を `${B}` と囲むのは、Bash ツールが zsh で、`"$B:refs/..."` の `:r` が修飾子に解釈されて `masterefs/...` になるため（実際に起きた）。
  `origin` の同名ブランチを使わないのは、fork PR では `origin` が fork で、古い同名ブランチがあると違う diff を見るため。
  `refs/heads/` を付けるのは、ブランチ名だけだと同名のタグが取れるため（再現済み）。
  `FETCH_HEAD` を使わないのは、他のシェルや IDE の fetch で上書きされるため。`refs/worktree/` に置くのは、それ以外の `refs/` 配下が worktree 間で共有され、
  別 worktree の別 PR のレビューに上書きされるため（git worktree の文書）。専用 ref は次回 `+` 付きの fetch で上書きされるので消さなくてよい。
  `--base` と独自プロンプトは排他。`--json` / `-o` は無い
- 出力: `codex review … >"$out" 2>&1; echo $?` のように stdout と stderr を `mktemp -d` 配下の 1 ファイルに保存し、exit status も記録する（進行ログは stderr に出る）。
  ただし base が解決できなくても exit は 0 で、stdout は「Review blocked …」の 1 行になるので、終了コードだけで成否を判断しない。
  末尾に findings が無く blocked / `code-mode host` 等のエラーだけなら、`codex review --base <出力しておいた SHA>` だけを 1 回だけ再実行し（`&&` 連結ごと再実行すると fetch し直して base が動き得る）、
  2 回目も同じならユーザーに報告する。
  実行中に `brew upgrade` で Codex が入れ替わるとこの状態になる（2026-12-20 に 0.177.4 → 0.179.0 で発生）
- `--trust` は付けない。未信頼のリポジトリでもレビューは走り、読まれないのはプロジェクトの config と MCP だけ。
  `--trust` は将来のセッションにも残り、MCP を sandbox の外で動かし得るので、信頼を保存するかはユーザーに確認してから
- 確認: 指摘ごとにコード・再現・公式資料で検証し（claims.md）、妥当 / 見送りと理由を表で報告する。各ラウンドでユーザーの「進めて」を待つ（自走しない）
- 修正: 承認後、編集の前に HEAD がレビューした SHA のままで作業ツリーがきれいなことを再確認し、違えば止めて聞く
  （承認待ちの間にブランチ切替や編集があると、承認された版と違うコードに修正を当てる）。
  そのうえでプランモード → 修正 → 1 コミット（Why）→ PR の head と同じリモート・ブランチへ明示して push
  （`gh pr view <PR URL> --json headRefName,headRepositoryOwner` と、その head を指すリモート。無指定の push は `push.default` や upstream で別の場所へ行き得る）
  → push 後に PR の `headRefOid` が新しい HEAD になったことを確認 → もう一度 `codex review`。
  妥当と判断した指摘が未解決で残っておらず、新規指摘も無い（残りは見送りだけ）になったら終了。直したつもりの指摘が同じ内容で再出したら未解決として扱う
- 記録: 指摘と対応（直した / 見送った理由）を 1 ラウンド 1 件で PR コメントに投稿する。投稿前にユーザーの確認を取る
- Codex の指摘が誤りなら根拠を添えて見送る。妥当と判断した指摘は、自分の設計が原因でもそう書く
