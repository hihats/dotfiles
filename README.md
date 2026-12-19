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

コーディングエージェント（Claude Code、Codex CLI）の配置・プラグイン・Codexの設定は[.agents/README.md](.agents/README.md)を参照。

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
基本はDockerで開発するが、ローカルでちょっとしたスクリプトを動かすケースのためにrbenvで入れる。グローバルは`~/.rbenv/version`（`rbenv global`）で決め、Homebrewの`ruby`は使わない。`/usr/bin/ruby`はApple同梱（2.6系）でOSが更新するものなので触らない。

```bash
rbenv install 3.3.14
rbenv global 3.3.14
rbenv exec gem install bundler
```

#### セキュリティリリース時の点検
Rubyのセキュリティリリース（[公式ニュース](https://www.ruby-lang.org/en/news/)）が出たら、このMac上のRuby実体とピン留めをまとめて点検する。Node版（[Node Env](#node-env)）と同じ使い勝手。

```bash
./check-ruby-versions.sh                 # このMacの実体と ~/github 配下のピンを点検
./check-ruby-versions.sh 3.3.9 4.0.9     # 任意のバージョンを追加で判定
```

このリポジトリをcloneしていない人は[hihats/homebrew-tap](https://github.com/hihats/homebrew-tap)から入れる（コマンド名は`check-ruby-versions`）。Formulaはこの変更のマージ後に`v0.2.0`タグを打ってから公開する。公開までは上のようにcloneして実行する。

```bash
brew tap hihats/tap
brew install hihats/tap/check-ruby-versions
```

点検対象: Homebrewの`ruby`/`ruby@N.N`、`~/.rbenv/versions`（シンボリックリンクは実体の版で判定）、PATH上のその他のruby、asdfの`ruby`、`~/github`配下（深さ3）の`.ruby-version`/`.tool-versions`/`Gemfile`の`ruby "x.y.z"`。`/usr/bin/ruby`はAppleが更新するので参考表示のみ。ピン行の`SOURCE`は`pin:rbenv`/`pin:asdf`で、そのピンをどのツール基準でインストール状態と更新手順を判定したかを示す。`.tool-versions`はasdf。`.ruby-version`と`Gemfile`はPATH上で最初に現れるrbenv/asdfの`ruby`のshimのツール（その前に別のrubyがあっても。asdfは`~/.asdfrc`で`legacy_version_file = yes`のときだけ読む）で、shimが無ければrbenv、rbenvも無ければasdf。どれでもなければ`pin`で、手順は一般形になる。asdfが無いMacでは`.tool-versions`のピンに実行できる手順が無い旨を出す。`(installed, runs 3.3.9)`は、ピンの版のディレクトリがシンボリックリンクなどで別の版を起動していることを示す。`(installed, but bin/ruby does not run)`は版のディレクトリはあるが`bin/ruby`が動かないこと、`(installed, but asdf marks it incomplete)`はasdfの`install-locks`が残っていてasdf自身が未完了扱いにする版であること。`/`を含むなど1つのパス要素でないピン値は、インストール状態を見ない。ピンファイルはCRLFでも読める。

判定は[www.ruby-lang.org](https://github.com/ruby/www.ruby-lang.org)の`_data/releases.yml`（リリース一覧）と`_data/branches.yml`（系列の保守状況）に基づく。Nodeの`index.json`と違いリリース一覧にセキュリティリリースのフラグが無いので、手元より新しい同系列のリリース告知を取得し、本文が「security fix」「vulnerabilit」「CVE-」のいずれかを含めばセキュリティリリースとみなす。告知の取得は手元より新しいリリースの分だけ（通常1〜5件、全体で3秒程度）。告知が取得できない、該当バージョンの告知でない（プロキシやログイン画面が返る）、本文の後に記事の終端（`</article>`）が無い、文字参照を除いて文字のある段落が無い、または`releases.yml`に告知URLが無い場合は exit 2 で止まり、OK/OUTDATED には化けない。

| STATUS | 意味 | exit code |
| --- | --- | --- |
| OK | 系列の最新 | 0 |
| OUTDATED | 最新ではないが、手元より新しいセキュリティリリースは無い | 0 |
| NEEDS_UPDATE | 手元より新しいセキュリティリリースがある（`SECURITY_FIX`列がその版） | 1 |
| EOL | 系列の保守が終了（`LATEST`/`SECURITY_FIX`は出さない。同系列に上げても解決しないため） | 1 |
| UNRESOLVED | `4.1.0-preview2`や`~> 3.3`など x.y.z 形式でないピン、`?`（rubyが実行できない実体や`bin/ruby`の無いディレクトリ）、または`incomplete`（asdfが未完了扱いにするインストール）。どちらも実体の行だけで、引数やピンの同じ文字列は形式外の値として扱う。手で確認 | 0 |
| UNKNOWN | その系列、またはそのバージョンが`releases.yml`に無い（typoや未リリース）。EOL系列でも未掲載ならUNKNOWN（`releases.yml`の掲載を正とする）。手で確認 | 0 |

`LINE_EOL`の`~`付きは`expected_eol_date`（予定）。スクリプトは修復しない。末尾の`Actions`に出るコマンドを確認して実行する。`brew list`が失敗したときは警告を出して表まで出し、Homebrewのrubyは PATH にあるものだけ判定して、NEEDS_UPDATE/EOL が無ければ点検未完了として exit 2 になる。参考表示の`/usr/bin/ruby`の告知が取れないときは警告だけで、exit code は管理対象の行で決まる。`rbenv install X`の`versions/X`が既にあるときは、修正版が既に動くなら`already installed`だけを出し、別の版が入っていれば先に付け替える案内を出す（ruby-buildは既存の名前では止まる）。

```bash
brew upgrade ruby-build               # rbenvが新しい版を知らない（definition not found）とき
rbenv install 3.3.14                  # ピン留めされた系列の修正版
rbenv global 3.3.14                   # ~/.rbenv/version が旧版を指しているとき（Actionsに出る）
```

EOL系列をピン留めしているプロジェクトは、そのリポジトリ側で点検が報告したピンファイル（`.ruby-version`・`.tool-versions`・`Gemfile`）を保守中の系列へ更新する必要がある。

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

### Node Env
グローバルのnodeはHomebrewの`node`（`/opt/homebrew/bin/node`）。nodenvはプロジェクトの`.node-version`に従うためのもので、`nodenv global`は`system`のままにしてHomebrew版へ委譲している。両者は共存させる。

:warning:**`.node-version`を持つディレクトリでは、nodenvのshimがそのバージョンを要求する。nodenv側に入っていないと`nodenv: version 'X' is not installed`で失敗する**（pyenvと同じ挙動）。

#### セキュリティリリース時の点検
Node.jsのセキュリティリリース（[公式アナウンス](https://nodejs.org/en/blog/vulnerability)）が出たら、このMac上のNode実体とピン留めをまとめて点検する。

```bash
./check-node-versions.sh                 # このMacの実体と ~/github 配下のピンを点検
./check-node-versions.sh 22.23.4 26.7.0  # 任意のバージョンを追加で判定
```

このリポジトリをcloneしていない人は[hihats/homebrew-tap](https://github.com/hihats/homebrew-tap)から入れる（コマンド名は`check-node-versions`）。スクリプト単体はMIT（ファイル先頭のSPDX表示）。

```bash
brew tap hihats/tap
brew install hihats/tap/check-node-versions   # 完全修飾名ならこのformulaだけが信頼される
```

点検対象: Homebrewの`node`/`node@N`、`~/.nodenv/versions`、PATH上のその他のnode、asdfの`nodejs`、`~/github`配下（深さ3）の`.node-version`/`.nvmrc`/`.tool-versions`。Cursor同梱やuvキャッシュ内のnodeはアプリ側が更新するので参考表示のみ。

判定は[nodejs.org/dist/index.json](https://nodejs.org/dist/index.json)の`security`フラグと[リリーススケジュール](https://github.com/nodejs/Release/blob/main/schedule.json)に基づく。

| STATUS | 意味 | exit code |
| --- | --- | --- |
| OK | 系列の最新 | 0 |
| OUTDATED | 最新ではないがセキュリティ修正版以上 | 0 |
| NEEDS_UPDATE | その系列の最新セキュリティ修正版より古い | 1 |
| EOL | 系列のサポートが終了 | 1 |
| UNRESOLVED | `lts/*`など x.y.z 形式でないピン。手で確認 | 0 |
| UNKNOWN | そのメジャー系列が`index.json`に無い（typoや未リリース）。手で確認 | 0 |

スクリプトは修復しない。末尾の`Actions`に出るコマンドを確認して実行する。

```bash
brew upgrade node                     # Homebrew版
brew upgrade node-build               # nodenvが新しい版を知らない（definition not found）とき
nodenv install 22.23.4                # ピン留めされた系列の修正版
```

EOL系列をピン留めしているプロジェクトは、そのリポジトリ側で`.node-version`をサポート中の系列へ更新する必要がある。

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
