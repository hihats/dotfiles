# Creation of an Environment 環境構築

## Mac OSX
[XCode Install](https://developer.apple.com/jp/xcode/)
```zsh
$ sudo xcodebuild -license
# install homebrew
$ /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/master/install.sh)"
# enable brew-bundle
$ brew tap homebrew/bundle
```
:warning:**brewdlerは[bundle](https://github.com/Homebrew/homebrew-bundle)にReplaceされたようです**

```zsh
$ mkdir -p ~/github/hihats && cd ~/github/hihats
$ git clone https://github.com/hihats/dotfiles.git
$ git clone https://github.com/mbadolato/iTerm2-Color-Schemes
```
ここではMacOS標準搭載のgitを使い、以後はbrew installしたgitを使う

Applications can be in [Brewfile](https://github.com/hihats/dotfiles/blob/master/Brewfile)

```bash
$ cd dotfiles
$ brew bundle
```

### bashrc,vimrcなど

```bash
$ sh makesymlink.sh
```
:warning:**ssh/configは公開可能なものだけかチェック**

:warning:**起動中のClaude Codeセッションが張り替え直後のsymlinkを消すことがあるので、Claude Codeを終了してから実行する**

ツール中立の資産は`.agents/`配下に置く。グローバル指示`AGENTS.md`、自作スキル（`.agents/skills/`、例: バックログをINVEST/SMARTで判定する`invest`）、共有ルール（`.agents/rules/`、例: 主張と推論を分ける`claims.md`）がここにあり、同じスクリプトでClaude Code用には`~/.claude/skills/`・`~/.claude/rules/`へ、Codex用には`~/.codex/AGENTS.md`・`~/.agents/skills/`・`~/.codex/instructions/`へsymlinkされる。`~/.claude/CLAUDE.md`だけはsymlinkでなく`@~/.agents/AGENTS.md`を書いた実ファイルとして作る（既にあればimport行が無いときだけ足すので、Claude専用のグローバル指示を`AGENTS.md`の外に足せる。Coworkは`~/.claude/CLAUDE.md`を読まないので、Cowork向けの指示はCoworkの設定画面に置く）。Claude Code固有のルール（`.claude/rules/`、例: worktreeの使い分けを定めた`worktree.md`）は`~/.claude/rules/`にだけ張る。

hookスクリプト（`.claude/hooks/`配下）も同様に`~/.claude/hooks/`へsymlinkされる。スクリプト本体はここに置き、どのイベントで呼ぶかはプロジェクト側の`.claude/settings.local.json`で絶対パス指定する（例: `inject-review-practices.sh`は、コードレビュー系スキルの起動時に、そのリポジトリ内（worktreeで作業中はそのworktree）で追跡されている`code_review_practices.md`（置き場所は問わない）とCLAUDE.mdの観点を参照させる。対象ファイルがないリポジトリでは何もしない。パスに非ASCIIを含む`code_review_practices.md`は対象外で、hookが警告を出す。Gitが引用符つきで出力するためで、パスはASCIIに揃える）。

### Claude Code プラグイン

`.claude/settings.json`は`hihats`マーケットプレイス（GitHubの[hihats/claude-plugins](https://github.com/hihats/claude-plugins)）を登録し、`meta-review@hihats`と`ocp-guard@hihats`を有効にしている。有効化は設定だけで、プラグイン本体がこの機体に取得されていないと動かない。meta-reviewの`PreCompact`、ocp-guardの`UserPromptSubmit`/`PreToolUse`のhookは、取得前はエラーにならず黙って動かないので、`makesymlink.sh`の後に取得して確認する:

```bash
claude plugin marketplace add hihats/claude-plugins
claude plugin install meta-review@hihats
claude plugin install ocp-guard@hihats
claude plugin list   # 2つが enabled なら OK
```

`marketplace add`は`settings.json`の宣言と重複するが、セッションを一度も起動していない機体では`claude plugin install`が宣言だけではマーケットプレイスを見つけられない（2026-11-05、Claude Code 2.1.318で確認。対話セッションを起動すればバックグラウンドで取得されるが、`/reload-plugins`が要る）。

プラグインを直すときは、`~/github/hihats/claude-plugins`の編集は即反映されない（GitHubソースはキャッシュにコピーされる）。pushしてから`claude plugin marketplace update hihats`と`claude plugin update <name>@hihats`を実行する。`plugin.json`の`version`を上げないと更新扱いにならない。試すだけなら`claude --plugin-dir <path>`で起動する。`claude plugin marketplace remove hihats`はmeta-reviewの記録（`~/.claude/plugins/data/meta-review-hihats/`）ごと消すので使わない。

### Codex CLI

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

### Takumi Guard Key（npm/uvのパッケージ取得プロキシ）
`npm`・`uv`は[Takumi Guard](https://shisho.dev/docs/t/guard/quickstart/)（悪性パッケージをブロックするnpm/PyPI向けセキュリティプロキシ）経由でパッケージを取得する設定になっている。認証トークンはリポジトリに含めていないので、初回セットアップ時に各自で用意する。

1. Takumi Guardでトークンを発行する
2. `~/.zshenv.local`（gitignore対象、リポジトリには含まれないファイル）を作成し、発行したトークンを設定する
   ```sh
   export TAKUMI_GUARD_TOKEN="発行したトークン"
   ```
3. 新しいシェルを開くと反映される（`.npmrc`の`_authToken`、`.zshenv`の`UV_DEFAULT_INDEX`がこの値を参照する）

:warning:**`~/.zshenv.local`はgitignore対象。トークンを直接`.npmrc`や`.zshenv`に書き込まないこと**

### Finicky設定
URLを自動的に適切なブラウザで開くためのFinicky v4設定

設定ファイル: `.finicky.js`

#### Finicky v4対応
- ECMAScript modules (`export default`) を使用
- 新しいURL interfaces対応
- オンデマンド起動でリソース消費削減

#### トラブルシューティング

**設定変更が反映されない場合:**
1. Finicky.appを再起動
   ```bash
   $ open -a Finicky
   ```

2. キャッシュクリア（古いバージョンから移行時）
   ```bash
   $ pkill -f finicky
   $ rm -rf ~/Library/Caches/net.kassett.finicky  # v3キャッシュ
   $ rm -rf ~/Library/Caches/se.johnste.finicky   # v4キャッシュ
   ```

### Neovim
Neovim + lazy.nvim 構成

#### ディレクトリ構成

```
.config/nvim/
├── init.lua                 -- エントリポイント（読み込み順序を制御）
└── lua/
    ├── config/
    │   ├── options.lua      -- Vim オプション（.vimrc から移植 + 拡張）
    │   ├── keymaps.lua      -- キーマッピング（リーダー: Space）
    │   └── lazy.lua         -- lazy.nvim ブートストラップ
    └── plugins/
        ├── lsp.lua          -- LSP + Mason（サーバー自動管理）
        ├── cmp.lua          -- blink.cmp（補完エンジン）
        ├── treesitter.lua   -- Tree-sitter（構文解析）
        ├── telescope.lua    -- ファジーファインダー
        ├── ui.lua           -- カラースキーム + ステータスライン + which-key
        ├── git.lua          -- Git 差分表示
        └── ai.lua           -- AI コーディング支援
```

#### プラグイン一覧

| プラグイン | 用途 | 備考 |
|-----------|------|------|
| [folke/lazy.nvim](https://github.com/folke/lazy.nvim) | プラグインマネージャ | 遅延ロード対応、`lua/plugins/` を自動スキャン |
| [neovim/nvim-lspconfig](https://github.com/neovim/nvim-lspconfig) | LSP クライアント設定 | `gd`, `gr`, `K`, `<leader>ca` 等のキーマップ付き |
| [williamboman/mason.nvim](https://github.com/williamboman/mason.nvim) | LSP サーバー管理 | `lua_ls`, `ts_ls`, `pyright` を自動インストール |
| [saghen/blink.cmp](https://github.com/saghen/blink.cmp) | 補完エンジン | nvim-cmp の後継、Rust 製で高速 |
| [nvim-treesitter/nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter) | シンタックスハイライト | 高精度な構文解析ベースのハイライト + インデント |
| [nvim-telescope/telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) | ファジーファインダー | fzf-native 拡張で高速ソート |
| [folke/tokyonight.nvim](https://github.com/folke/tokyonight.nvim) | カラースキーム | night スタイル |
| [nvim-lualine/lualine.nvim](https://github.com/nvim-lualine/lualine.nvim) | ステータスライン | モード / ファイル名 / Git / 診断を表示 |
| [folke/which-key.nvim](https://github.com/folke/which-key.nvim) | キーバインド表示 | リーダーキー押下後に候補をポップアップ |
| [lewis6991/gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim) | Git 差分表示 | signcolumn に追加/変更/削除を表示 |
| [yetone/avante.nvim](https://github.com/yetone/avante.nvim) | AI コーディング支援 | Claude 連携（`ANTHROPIC_API_KEY` 環境変数が必要） |

#### 主要キーマップ

| キー | モード | 動作 |
|------|--------|------|
| `Space` | - | リーダーキー |
| `<leader>ff` | Normal | ファイル検索 (Telescope) |
| `<leader>fg` | Normal | テキスト検索 (live grep) |
| `<leader>fb` | Normal | バッファ一覧 |
| `<leader>fr` | Normal | 最近のファイル |
| `<leader>/` | Normal | バッファ内検索 |
| `gd` | Normal | 定義へジャンプ (LSP) |
| `gr` | Normal | 参照一覧 (LSP) |
| `K` | Normal | ホバー情報 (LSP) |
| `<leader>ca` | Normal | コードアクション (LSP) |
| `<leader>rn` | Normal | リネーム (LSP) |
| `]h` / `[h` | Normal | 次/前の Git hunk |
| `<leader>gb` | Normal | Git blame |
| `C-h/j/k/l` | Normal | ウィンドウ移動 |
| `S-h` / `S-l` | Normal | 前/次のバッファ |
| `J` / `K` | Visual | 行を上下に移動 |

#### ヘルスチェック

```bash
$ nvim
:checkhealth          # 全体の環境確認
:Lazy                 # プラグイン管理画面
:Mason                # LSP サーバー管理画面
```

#### LSP サーバーの追加

`plugins/lsp.lua` の `ensure_installed` にサーバー名を追加すると Mason が自動インストール:

```lua
ensure_installed = {
  "lua_ls",
  "ts_ls",
  "pyright",
  "gopls",         -- 追加例: Go
  "rust_analyzer", -- 追加例: Rust
},
```

利用可能なサーバー一覧: `:Mason` で確認、または [mason-lspconfig README](https://github.com/williamboman/mason-lspconfig.nvim#available-lsp-servers) を参照。

---

### Ruby Env
基本はDockerで開発するが、ローカルでちょっとしたスクリプトを動かすケースなど
```bash
rbenv global 2.2.0
rbenv rehash

rbenv exec gem install bundler
```

### Python Env
pyenvとuvを併用する。役割は分けてあり、片方がもう片方を置き換えることはない。

| 用途 | 使うもの |
| --- | --- |
| リポジトリ外でちょっとしたスクリプトを動かす、素の`python`を叩く | pyenv |
| Pythonプロジェクトの開発（依存・仮想環境・Python本体） | uv |

#### なぜpyenvを残すか
pyenvはshimをPATHに置くので、ディレクトリを移動するだけで素の`python`が`.python-version`に追従する。uvはshimを持たず、`.python-version`を読むのは`uv run`・`uv venv`・`uv sync`などのuvコマンドの中だけなので、この挙動は代替できない。そのためグローバルのPythonはpyenvに任せたままにしている。

#### uvプロジェクトのセットアップ
uvは既定でuv管理のPython（`~/.local/share/uv/python`配下）を優先する。ただし互換するuv管理版が無い場合は、ダウンロードより先にpyenvで入れたPythonなど既存のPythonを使う。uv管理版を確実に使うなら`uv python install <version>`で入れておく。プロジェクトに`.envrc`を置くと、direnvが`.venv`をPATH先頭に載せるので、素の`python`や`pytest`がそのまま通る。

```bash
cd path/to/project
uv init                  # 既存プロジェクトなら不要
echo 'layout uv' > .envrc
direnv allow
which python             # => path/to/project/.venv/bin/python
```

`layout uv`の実体は`.config/direnv/direnvrc`の`layout_uv`で、`.venv`が無ければ`uv venv`で作ってからPATHに追加する。

:warning:**`.envrc`を置かずに素の`python`を叩くと、pyenvのshimがプロジェクトの`.python-version`を読みに行き、そのバージョンがpyenv側に無いと`pyenv: version 'X' is not installed`で失敗する。** `.envrc`を置くか、`uv run python ...`の形で実行する。

パッケージの取得は[Takumi Guard](#takumi-guard-keynpmuvのパッケージ取得プロキシ)経由になる（`.zshenv`の`UV_DEFAULT_INDEX`）。

### atom
[sync setting](https://github.com/atom-community/sync-settings)で設定を同期
- Copy the access token to Sync Settings configuration.(別保管)
- [Gist ID](https://gist.github.com/hihats/e6d56a103a8e61be4f32) (username/******部)を設定する

ローカルは以上

## aws EC2 instance setup
```bash
$ sudo vim /etc/hosts
$ sudo vim /etc/sysconfig/network
$ sudo ln -sf /usr/share/zoneinfo/Asia/Tokyo /etc/localtime
$ sudo vim /etc/sysconfig/clock
ZONE="Asia/Tokyo"
```
### create user
```bash
$ sudo useradd hihats
$ sudo passwd hihats
$ sudo visudo
$ sudo gpasswd -a hihats wheel
```
### install middleware

```bash
$ sudo vim /etc/sysconfig/i18n
sudo yum update
sudo yum install ruby-devel gcc sqlite-devel gcc-c++
sudo yum install openssl-devel readline-devel zlib-devel curl-devel libyaml-devel
sudo yum list
sudo yum list | grep mysql
sudo yum install patch
yum repolist
sudo yum install mysql-server mysql-devel
sudo yum install httpd httpd-devel
sudo yum install graphviz
sudo yum install memcached
sudo yum install make bzip2 autoconf automake libtool bison git
sudo yum install libffi
sudo yum install libffi-devel
```


### LinuxにRails環境構築
[Linux環境へrbenv install](http://weblabo.oscasierra.net/install-rbenv-rubybuild-to-redhat/)
[rbenvをシステムワイドにインストールする](http://office.tsukuba-bunko.org/ppoi/entry/systemwide-rbenv)
[CentOSでsystem wideなrbenv+ruby-build環境を構築する](http://nomnel.net/blog/centos-system-wide-rbenv-and-ruby-build/)

root
```bash
cd /usr/local/
git clone https://github.com/sstephenson/rbenv.git
echo 'export RBENV_ROOT="/usr/local/rbenv"' >> /etc/profile
echo 'export PATH="${RBENV_ROOT}/bin:${PATH}"' >> /etc/profile
echo 'eval "$(rbenv init -)"' >> /etc/profile
cat /etc/profile

mkdir rbenv/plugins
cd rbenv/plugins/
git clone git://github.com/sstephenson/ruby-build.git
. /etc/profile
rbenv install -l
rbenv install 2.0.0-p643
rbenv global 2.0.0-p643
ruby -v
exit
grep 'secure_path' /etc/sudoers
grep -n 'secure_path' /etc/sudoers
vim /etc/sudoers
exit
cd /usr/local/
mkdir rbenv/shims rbenv/versions
groupadd rbenv
chgrp -R rbenv rbenv
chmod -R g+rwxXs rbenv =>  Seccurity Error!!
```

SGID権限はRuby2.0以降でErrorとなる
:warning:[システムワイドな rbenv の SecurityError](http://indeep.xyz/system-wide-rbenv-securityerror/)
```bash
sudo visudo
bash -c 'cat <<\__EOT__ >> ~/.bash_profile
export RBENV_ROOT="/usr/local/rbenv"
export PATH="${RBENV_ROOT}/bin:${PATH}"
eval "$(rbenv init -)"
__EOT__'

sudo gem install passenger
```
root

	passenger-install-apache2-module

### LinuxにPython環境構築
pyenv install
```bash
$ cd /usr/local/
$ git clone https://github.com/yyuu/pyenv.git
$ echo 'export PYENV_ROOT="/usr/local/pyenv"' >> /etc/profile
$ echo 'export PATH="${PYENV_ROOT}/bin:${PATH}"' >> /etc/profile
$ echo 'eval "$(pyenv init -)"' >> /etc/profile
```
python install (e.g. 3.5.0)
```bash
$ pyenv install 3.5.0
$ pyenv global 3.5.0
$ pyenv local 3.5.0
$ sudo pip install --upgrade pip
```

### LinuxにPHP環境構築
phpenv使用
```bash
$ cd /usr/local/
$ git clone https://github.com/CHH/phpenv
$ cd phpenv/bin
$ ./phpenv-install.sh
$ echo 'export PHPENV_ROOT="/usr/local/phpenv"' >> /etc/profile

$ yum install bison re2c
$ yum install libxml2 libxml2-devel
$ yum install jpeglib.h
$ yum install libpng-devel libjpeg-devel
$ yum install libmcrypt-devel.x86_64
$ yum install libtidy libtidy-devel
$ yum install autoconf.noarch
$ export PHPENV_APACHE_MODULE_PATH="/etc/httpd/modules"
$ vim plugins/php-build/share/php-build/default_configure_options
$ phpenv install 5.6.14
$ phpenv rehash
$ phpenv global 5.6.14
$ cp /usr/lib64/httpd/modules/libphp5.so versions/5.6.14/
```
[20+ common PHP compilation errors and fix – Unix](http://crybit.com/20-common-php-compilation-errors-and-fix-unix/)  
Apache
[phpenvをシステムワイドにインストールする方法](http://qiita.com/ryurock/items/2b8eb451f12761c18b9c)  
[phpenv+php-build環境によるphpバージョン管理~Mac（Yosemite）編~](http://qiita.com/omega999/items/c5b1c177331f8d342efd)  
[ubuntuにphp-buildでphp5.5を入れるためにシェルスクリプトと格闘した記録](http://hirobanex.net/article/2013/09/1379231000)  
`rbenv: version \`2.2.3\' is not installed (set by RBENV_VERSION environment variable)`とRBENV_VERSIONについて怒られる場合がある。phpenvがRBENV_VERSION変数を見に行ってしまっている。

### Passenger install
EC2のt2.microではメモリが足りなくてコンパイル出来ませんでした。t2.small以上を選択する必要があります。
[Virtual Memory Exhausted: Cannot Allocate Memory While Install Passenger on AWS](http://dynamicy.github.io/blog/2014/11/01/virtual-memory-exhausted/)


### apacehグループにgpasswdで追加できない問題発生
/etc/groupにはある


### MySQL起動
	CREATE USER
	SET PASSWORD for hihats = PASSWORD('******');
	GRANT ALL PRIVILEGES ON *.* TO
	CREATE DATABASE itbee_development DEFAULT CHARACTER SET utf8;
