# コーディングエージェントの設定

Claude Code と Codex CLI の設定・運用について

## 配置とsymlink

ツール中立の資産は`.agents/`配下に置く。グローバル指示`AGENTS.md`、自作スキル（`.agents/skills/`、例: バックログをINVEST/SMARTで判定する`invest`）、共有ルール（`.agents/rules/`、例: 主張と推論を分ける`claims.md`）がここにあり、同じスクリプトでClaude Code用には`~/.claude/skills/`・`~/.claude/rules/`へ、Codex用には`~/.codex/AGENTS.md`・`~/.agents/skills/`・`~/.codex/instructions/`へsymlinkされる。`~/.claude/CLAUDE.md`だけはsymlinkでなく`@~/.agents/AGENTS.md`を書いた実ファイルとして作る（既にあればimport行が無いときだけ足すので、Claude専用のグローバル指示を`AGENTS.md`の外に足せる。Coworkは`~/.claude/CLAUDE.md`を読まないので、Cowork向けの指示はCoworkの設定画面に置く）。Claude Code固有のルール（`.claude/rules/`、例: worktreeの使い分けを定めた`worktree.md`）は`~/.claude/rules/`にだけ張る。

hookスクリプト（`.claude/hooks/`配下）も同様に`~/.claude/hooks/`へsymlinkされる。スクリプト本体はここに置き、どのイベントで呼ぶかはプロジェクト側の`.claude/settings.local.json`で絶対パス指定する（例: `inject-review-practices.sh`は、コードレビュー系スキルの起動時に、そのリポジトリ内（worktreeで作業中はそのworktree）で追跡されている`code_review_practices.md`（置き場所は問わない）とCLAUDE.mdの観点を参照させる。対象ファイルがないリポジトリでは何もしない。パスに非ASCIIを含む`code_review_practices.md`は対象外で、hookが警告を出す。Gitが引用符つきで出力するためで、パスはASCIIに揃える）。

## `~/github/hihats/`配下だけに効くClaudeの指示

`.claude/github-hihats.CLAUDE.md`を`~/github/hihats/CLAUDE.md`へ張る（`makesymlink.sh`）。Claude Codeは`CLAUDE.md`を作業ディレクトリとその上位ディレクトリから読むので、配下のどのリポジトリ（worktree含む）で始めたセッションにも効き、`~/github/`配下の他のディレクトリには効かない（[Claude Code docs: Manage Claude's memory](https://code.claude.com/docs/en/memory)）。

- `~/.claude/rules/`に置かない理由: ユーザーレベルのルールは全プロジェクトに効く。`paths:`で絞れるのは「作業ディレクトリ相対のパスに一致するファイルをRead/Editしたとき」だけで、ディレクトリツリーでは絞れない
- Codexには渡らない: Codexは`AGENTS.md`（と`config.toml`で足した`CLAUDE.md`フォールバック）をリポジトリのルートからcwdまでしか探さない（Codex docsの記述に基づく。実機では未確認）
- 副作用: 作業ディレクトリかその上に`CLAUDE.md`があると、Claude Codeは既定では`AGENTS.md`を読まない（同docsの"Project instructions"）。`~/github/hihats/`配下のAGENTS-onlyリポジトリ（2026-12-20時点で`jp-pii-workbench`）では、親の`CLAUDE.md`を置いた途端にリポジトリの`AGENTS.md`が読まれなくなる（実機で確認）
  - 対処: 該当リポジトリに`@AGENTS.md`の1行だけの`CLAUDE.md`を置く。親の`CLAUDE.md`からimportできないのは、importが書いた側のファイルからの相対で解決されるため
  - 全体設定`claude-md-and-agents-md`（両方を読む）を採らないのは、`~/github/hihats/`の外にCLAUDE.mdとAGENTS.mdの両方を持つリポジトリが4つあり、重複や余分な読み込みが起きるため

### 今の内容: PRを出したらCodexにレビューさせ、Claudeが確認するループ

手順（コマンドの形は`.claude/github-hihats.CLAUDE.md`に書いてある）:

1. PRはURLで持ち回る（作成時のURLを使う）。失ったときだけ、push先（ホスト込み）と直前のpushの宛先ブランチから1回だけ探し、見つかった候補は人に確認してから使う。絞れなければURLを聞く
2. 作業ツリーがきれいで、`HEAD`がPRのheadと一致していることを確かめる。崩れていれば直さずに止めて人に聞く
3. PRのbaseブランチ（`gh pr view <URL> --json baseRefName`）を、fetch URLがtarget（ホスト込み）を指すリモートから`refs/heads/<base>`でworktree固有の`refs/worktree/`配下の専用refに`git fetch`し、SHAに固定する
4. `codex review --base <SHA>`で指摘を取る。stdoutとstderrは1ファイルに保存して読む
5. 各指摘を再現や公式資料で検証し、妥当/見送りを報告して承認を得る
6. 編集前に承認時の`HEAD`と作業ツリーを再確認してから修正し、PRのheadと同じ先へpushして再レビューする。妥当と判断した指摘が未解決で残らず、新規指摘も無くなるまで繰り返す（同じ指摘の再出は未解決）
7. 各ラウンドの指摘と対応はPRコメントに1件ずつ記録する

そうしている理由:

- PRをURLで持つ: 番号や引数なしの`gh pr view`は、`gh`の既定リポジトリや現在のブランチに依存して取り違える
- 作業ツリーをきれいにしておく: Codexは作業ツリーとmerge-baseを比べるので、未コミットの編集が指摘に混ざる
- baseはPRのbaseブランチで、既定ブランチではない: スタックPRで親の差分が混ざらないため
- fetch元はfetch URLがtargetを指すリモート: fork PRで`origin`の同名ブランチを見ないため。無ければ`origin`と同じプロトコルのURLを使う（HTTPS固定だとSSHのみの私有リポジトリで失敗する）
- `refs/heads/`を付ける: 同名タグに負けないため
- `FETCH_HEAD`を使わない: 他のfetchで上書きされるため。`refs/`配下の通常のrefも共有で、別worktreeのレビューに上書きされるので`refs/worktree/`配下にする
- fetchからレビューまで`&&`で連結する: Codexは無いrefを渡されても`origin/<base>`に切り替えて続行するので、fetchの失敗を結果から見分けられないため
- refspecの変数は`${B}`と囲む: Bashツールはzshなので、`"$B:refs/..."`の`:r`が修飾子になる（fetchの失敗と`:r`の件はどちらも2026-12-20に実際に起きた）

`codex review`の制約（codex-cli 0.179.0、[Codex CLI reference](https://developers.openai.com/codex/cli/reference)）:

- `--base`と独自プロンプトは排他。`--json`や`-o`は無い
- 進行ログはstderrに出る。exit statusはbaseが解決できなくても0なので、末尾の文面で成否を判断する
- findingsが無く`code-mode host`等のエラーだけなら、`codex review`だけを同じSHAで1回だけ再実行する（2026-12-20に、実行中のHomebrewによるCodex更新で旧版のディレクトリが消えて発生。再実行で回復）
- `--trust`は付けない。未信頼のリポジトリでもレビューは走り、読まれないのはプロジェクトのconfigとMCPだけ。信頼は将来のセッションにも残り、MCPをsandboxの外で動かし得るので、保存するかは人が決める

## Claude Code プラグイン

`.claude/settings.json`は`hihats`マーケットプレイス（GitHubの[hihats/claude-plugins](https://github.com/hihats/claude-plugins)）を登録し、`meta-review@hihats`と`ocp-guard@hihats`を有効にしている。有効化は設定だけで、プラグイン本体がこの機体に取得されていないと動かない。meta-reviewの`PreCompact`、ocp-guardの`UserPromptSubmit`/`PreToolUse`のhookは、取得前はエラーにならず黙って動かないので、`makesymlink.sh`の後に取得して確認する:

```bash
claude plugin marketplace add hihats/claude-plugins
claude plugin install meta-review@hihats
claude plugin install ocp-guard@hihats
claude plugin list   # 2つが enabled なら OK
```

`marketplace add`は`settings.json`の宣言と重複するが、セッションを一度も起動していない機体では`claude plugin install`が宣言だけではマーケットプレイスを見つけられない（2026-11-05、Claude Code 2.1.318で確認。対話セッションを起動すればバックグラウンドで取得されるが、`/reload-plugins`が要る）。

プラグインを直すときは、`~/github/hihats/claude-plugins`の編集は即反映されない（GitHubソースはキャッシュにコピーされる）。pushしてから`claude plugin marketplace update hihats`と`claude plugin update <name>@hihats`を実行する。`plugin.json`の`version`を上げないと更新扱いにならない。試すだけなら`claude --plugin-dir <path>`で起動する。`claude plugin marketplace remove hihats`はmeta-reviewの記録（`~/.claude/plugins/data/meta-review-hihats/`）ごと消すので使わない。

## Codex CLI

`brew bundle`で`codex`（cask）が入る。初回は`codex login`（ChatGPTアカウント）を自分で実行する。設定は`codex/`配下で管理し、`makesymlink.sh`が`~/.codex/`へsymlinkする。

置き場を`.codex/`ではなく`codex/`にしているのは、Codexが`<repo>/.codex/`を信頼済みプロジェクトの設定層として`~/.codex/`と「両方」読むため。`.codex/`に置くと、このリポジトリで作業するときだけ同じ`config.toml`・`hooks.json`・`rules/`が二重にロードされ、hookで注入する共有ルールが文脈に2回入る（2026-11-02、codex-cli 0.166.0で確認。リポジトリ外では1回）。`.claude/`はプロジェクト設定として読まれる前提の配置なので同じ扱いにはしていない。

| ファイル | 役割 |
|---|---|
| `codex/config.toml` | 承認ポリシー（`on-request`）、sandbox（`workspace-write`、ネットワーク無効）、`CLAUDE.md`しかないリポジトリ向けのフォールバック、MCP（context7） |
| `codex/hooks.json` | `SessionStart`で`~/.codex/instructions/*.md`（共有ルール）を文脈に流す仕組み。iTerm2のSession Status連携（`cc-status --agent codex`、iTerm2 3.7.5以降）は入れていない |
| `codex/rules/dotfiles.rules` | コマンドの許可/禁止。`.claude/settings.json`のBash denyを前方一致ルールに写したもの。allowはsandboxの外で実行される（Claudeのallowとは意味が違う）ので、`gh`の読み取り系にだけ付けている。`git`は`.git`が読み取り専用で毎回確認になるが、hookやfilterで任意コマンドを起動しうるのでallowしない。`codex execpolicy check --rules codex/rules/dotfiles.rules -- <コマンド>`で確認できる |

`[sandbox_workspace_write]`の`network_access`は`false`。`gh`の読み取り系はallow（sandbox外）なので影響せず、`git push`・`git fetch`・パッケージ導入などネットワークが要るコマンドは毎回エスカレーション確認になる。前方一致ルールでは`git -C . push origin +HEAD:main`のようにグローバルオプションを前に置いた形を拾えないので、pushの歯止めはこの設定に置く。設定変更後は新しいCodexセッションを開始する。

Claude Codeとの差分:
- hookは初回起動時に`/hooks`で信頼（trust）する必要がある
- `.claude/rules/`相当の仕組みがないため、共有ルールはhookで注入する。Claude固有の`worktree.md`はCodexには渡らない
- `Read`/`Edit`のdeny（`.env`や認証情報）に相当する設定が`sandbox_mode`方式にはない。AGENTS.mdで指示するにとどまる
- 前方一致ルールなので、`git push origin --force`のようにフラグが後ろに来る形は禁止できない。ネットワークを切ってあるので、この形もエスカレーション確認で止まる
- `git pull`はallowにしていない。`--upload-pack=`で任意コマンドをsandbox外で実行できるため。pullは`.git`への書き込みで毎回エスカレーション確認になる
- `git switch`もallowにしていない。post-checkout hookを起動し、`core.hooksPath`が作業ツリー内を指すリポジトリ（husky等）ではsandbox内で編集したhookがsandbox外で動くため。ブランチ切替は`.git`への書き込みでエスカレーション確認になる
- `git add`もallowにしていない。`core.fsmonitor`や`filter.<name>.clean`を設定から起動し、`~/.gitconfig`がこのリポジトリへのsymlinkなのでsandbox内で設定を書けるため
- `git push`は毎回確認にしている。前方一致では`-fu`のような組み合わせフラグや`+refspec`のforce pushを禁止に列挙しきれず、ネットワークを切る前はsandbox内からリモートに届いていたため。今は明示の確認を1段足す役割
- `rm`は`-r`系を禁止し、それ以外（`--recursive`を含む）は毎回確認にしている。前方一致では再帰フラグを列挙しきれず、Codex本体の危険コマンド判定も`-f`付きの`rm`しか見ないため
- Claude Codeのプラグイン（meta-review, ocp-guard）はCodexでは動かない
- Codexは`config.toml`に自分でも書き込む（プロジェクトのtrust、`codex mcp add`）。symlink先のこのリポジトリに差分が出るのは想定内
