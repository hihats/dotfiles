#!/bin/bash
# SPDX-License-Identifier: MIT
#
# check-ruby-versions.sh
#
# このMac上の Ruby 実体（Homebrew / rbenv / PATH / asdf）と、プロジェクトの
# .ruby-version 等のピン留めを ruby-lang.org のリリース情報と突き合わせ、
# セキュリティ修正版より古いもの・EOL 系列を報告する。
#
# 修復は行わない。表示した Actions を人が実行する。
#
# Usage:
#   ./check-ruby-versions.sh [VERSION ...]   # 引数のバージョンも判定対象に加える
# Exit:
#   0 = 全て OK / OUTDATED（非セキュリティ更新のみ）
#   1 = NEEDS_UPDATE か EOL が1件以上
#   2 = 前提ツール不足、リリース情報または告知の取得・内容の不備、点検の未完了（brew の一覧取得失敗。表は出す）

set -euo pipefail

BRANCHES_URL="${RUBY_BRANCHES_URL:-https://raw.githubusercontent.com/ruby/www.ruby-lang.org/master/_data/branches.yml}"
RELEASES_URL="${RUBY_RELEASES_URL:-https://raw.githubusercontent.com/ruby/www.ruby-lang.org/master/_data/releases.yml}"
NEWS_BASE="${RUBY_NEWS_BASE:-https://www.ruby-lang.org}"
PROJECT_ROOT="${RUBY_CHECK_PROJECT_ROOT:-$HOME/github}"
RBENV_ROOT="${RBENV_ROOT:-$HOME/.rbenv}"
ASDF_DIR="${ASDF_DATA_DIR:-$HOME/.asdf}"
SYSTEM_RUBY=/usr/bin/ruby
SYSTEM_RUBY_REAL="" # main で解決する。/usr/bin/ruby は Ruby.framework 配下の実体を exec するスタブなので、パス比較には実体が要る
TODAY="$(date +%Y-%m-%d)"

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
BRANCHES_JSON="$WORKDIR/branches.json"
RELEASES_JSON="$WORKDIR/releases.json"
RUBY_BUILD_LIST="$WORKDIR/ruby-build.txt"
POSTS_DIR="$WORKDIR/posts"
INCOMPLETE="$WORKDIR/incomplete" # discovery はパイプラインのサブシェルで動くので、未完了の印は変数ではなくファイルで伝える
mkdir -p "$POSTS_DIR"

# ---------- prerequisites ----------

require_tools() {
  local t
  for t in "$@"; do
    command -v "$t" >/dev/null || { echo "ERROR: $t is required" >&2; exit 2; }
  done
}

yaml_to_json() {
  # rbenv の shim は .ruby-version のあるディレクトリで「not installed」で落ちるので、
  # Apple 同梱の ruby を直接使う（macOS には必ずある）
  "$SYSTEM_RUBY" -rdate -ryaml -rjson -e 'puts JSON.generate(YAML.safe_load(STDIN.read, permitted_classes: [Date]))'
}

fetch_yaml_as_json() { # $1=url $2=dest(json) $3=jq predicate the document must satisfy
  local raw="$2.yml"
  if ! curl -fsSL --max-time 30 "$1" -o "$raw"; then
    echo "ERROR: failed to fetch $1" >&2
    exit 2
  fi
  # 「name: 4.0」は YAML では float で 4 に化けるので、変換前に引用符で囲む。
  # 200 で HTML が返る（プロキシ・captive portal）と変換か検証で止まり、OK 判定に化けない
  if ! sed -E 's/^(- name: )([0-9.]+)$/\1"\2"/' "$raw" | yaml_to_json >"$2" 2>/dev/null ||
    ! jq -e "$3" "$2" >/dev/null 2>&1; then
    echo "ERROR: unexpected content from $1 (not the expected YAML)" >&2
    exit 2
  fi
}

load_ruby_build_definitions() {
  # rbenv が無ければ空ファイル。後段の grep が「定義を知らない」と判定する
  : >"$RUBY_BUILD_LIST"
  command -v rbenv >/dev/null || return 0
  rbenv install --list-all 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' >"$RUBY_BUILD_LIST" || true
}

# ---------- discovery: emits "source<TAB>version<TAB>location" ----------

ruby_version_of() { # $1=ruby binary
  # 「ruby 2.6.10p210 (...)」の p210 はパッチレベルで、リリース番号ではない
  "$1" --version 2>/dev/null | awk '{ print $2 }' | sed -E 's/p[0-9]+$//'
}

ruby_executable_of() { # $1=ruby binary or shim -> path of the interpreter it actually runs
  # realpath では shim（rbenv/asdf のスクリプト）が shim 自身に解決され、どの Ruby を選んだか分からない。
  # RubyGems 無効（RUBYOPT=--disable=gems）だと RbConfig が自動では読まれないので明示する
  "$1" -rrbconfig -e 'puts RbConfig.ruby' 2>/dev/null
}

discover_homebrew() {
  local list="$WORKDIR/brew-list.txt"
  command -v brew >/dev/null || return 0
  # brew が壊れていると pipefail で discovery 全体が止まり、rbenv やピンの行まで消えるので、警告して続行する。
  # 未完了の印で is_brew_ruby_path の除外を解き、PATH にある Homebrew Ruby は PATH 行として判定し、最後に exit 2 にする
  HOMEBREW_NO_AUTO_UPDATE=1 brew list --versions >"$list" 2>/dev/null || {
    echo "WARNING: brew list failed; Homebrew rubies are checked only where they appear on PATH" >&2
    echo brew >>"$INCOMPLETE"
    return 0
  }
  awk '$1 ~ /^ruby(@[0-9.]+)?$/ {
      # 3.4.13_1 の _1 は Homebrew 側のリビジョンで Ruby の版ではない
      for (i = 2; i <= NF; i++) { v = $i; sub(/_[0-9]+$/, "", v); printf "homebrew:%s\t%s\tbrew formula %s\n", $1, v, $1 }
    }' "$list"
}

discover_rbenv() { discover_version_dirs rbenv "$RBENV_ROOT/versions"; }

discover_asdf() {
  # asdf list ruby は空一覧（0.17 は exit 1）と設定読込などの失敗を exit code で区別できないので、
  # インストール先（$ASDF_DATA_DIR/installs/ruby/<version>）を直接読む
  discover_version_dirs asdf "$ASDF_DIR/installs/ruby"
}

discover_version_dirs() { # $1=source $2=dir holding one install per subdirectory
  local d v
  [ -d "$2" ] || return 0
  for d in "$2"/*/; do
    [ -d "$d" ] || continue
    v="$(install_dir_version "$1" "$d")"
    printf '%s\t%s\t%s\n' "$1" "${v:-?}" "$d"
  done
}

install_dir_version() { # $1=source (rbenv / asdf) $2=install dir -> x.y.z / "incomplete" / nothing
  # asdf は install-locks/ruby/<名前> が残る版を未完了として一覧から外す（asdf internal/installs/installs.go、v0.20.2）。
  # bin/ruby が動いても途中までの実体なので OK にしない
  if [ "$1" = asdf ] && asdf_incomplete "$(basename "$2")"; then echo "incomplete"
  else version_dir_name "$2"
  fi
}

asdf_incomplete() { [ -e "$ASDF_DIR/install-locks/ruby/$1" ]; } # $1=install dir name

version_dir_name() { # $1=version dir -> x.y.z, or nothing when bin/ruby does not run
  # versions/ 直下はシンボリックリンクでもよい（rbenv README）。「4.0.3」という名前のリンクが別の版を指すこともあるので
  # 名前ではなく実体に聞く。名前で代用すると bin/ruby の無い空ディレクトリが OK に化け、失敗した実行の出力を採用すると
  # 壊れた実体が OK に化けるので、実行が成功したときだけ返す（PATH 行と同じ）。常に 0 で返し、呼び元の set -e に当てない。
  # global の照合（rbenv_global_hint）は名前のまま
  local v
  if v="$(ruby_version_of "$1/bin/ruby")"; then echo "$v"; fi
}

discover_path() {
  # Homebrew / rbenv / asdf 配下に解決される ruby は他の関数で数え、Apple 同梱は参考表示に回すので除外し、
  # それ以外の経路（手動配置など）だけを拾う
  local bin ver
  while IFS= read -r bin; do
    is_managed_path "$(resolve_ruby_path "$bin")" && continue
    ver="$(ruby_version_of "$bin")" || ver=""
    printf 'PATH\t%s\t%s\n' "${ver:-?}" "$bin"
  done < <(which -a ruby 2>/dev/null | sort -u)
}

resolve_ruby_path() { # $1=ruby binary or shim -> the interpreter it runs, else the link target, else itself
  # 実行できない shim は realpath で管理下と分かるので除外でき、管理外で実行できない ruby は呼び元が "?" で残して人に回す
  ruby_executable_of "$1" || realpath "$1" 2>/dev/null || echo "$1"
}

is_managed_path() { # $1=interpreter path
  is_brew_ruby_path "$1" || is_version_manager_path "$1" || is_system_ruby_path "$1"
}

is_brew_ruby_path() { # $1=path
  # prefix 全体を除外すると /usr/local/bin/ruby の手動配置（Intel Mac）まで消えるので、ruby formula の配下に限る。
  # brew の一覧が取れなかったときに Cellar 配下を除外すると、PATH で実行できる Homebrew Ruby まで見落とすので除外しない
  local brew_prefix
  grep -qx brew "$INCOMPLETE" 2>/dev/null && return 1
  brew_prefix="$(brew --prefix 2>/dev/null || echo /nonexistent)"
  [[ "$1" == "$brew_prefix"/Cellar/ruby*/* ]] || [[ "$1" == "$brew_prefix"/opt/ruby*/* ]]
}

is_version_manager_path() { # $1=path
  # asdf は installs/ruby に限らずデータディレクトリ全体。版未選択で実行できない shim は shims/ruby のまま残り、
  # installs/ruby だけだと管理外に見えて偽の UNRESOLVED 行になる
  [[ "$1" == "$RBENV_ROOT"/* ]] || [[ "$1" == "$ASDF_DIR"/* ]]
}

is_system_ruby_path() { # $1=path
  [ "$1" = "$SYSTEM_RUBY" ] || [ "$1" = "${SYSTEM_RUBY_REAL:-/nonexistent}" ]
}

discover_pinned() {
  local f
  while IFS= read -r f; do
    emit_pin_from_file "$f"
  done < <(find "$PROJECT_ROOT" -maxdepth 3 \( -name .ruby-version -o -name .tool-versions -o -name Gemfile \) \
    -not -path '*/node_modules/*' -not -path '*/vendor/*' 2>/dev/null | sort)
}

emit_pin_from_file() { # $1=pin file
  local f="$1" ver manager
  manager="$(pin_manager_of "$f")"
  # .tool-versions は 1 行に複数の版（フォールバック）を書けるので、1 版 1 行で回す。
  # 末尾改行の無い .ruby-version では read が最後の値で失敗するので、値が残っていれば回す
  while IFS= read -r ver || [ -n "$ver" ]; do
    [ -n "$ver" ] || continue
    printf 'pin%s\t%s\t%s%s\n' "${manager:+:$manager}" "$ver" "$f" "$(pin_install_state "$ver" "$manager")"
  done < <(pin_versions_of "$f")
}

pin_manager_of() { # $1=pin file -> rbenv / asdf / "" (the tool that reads this pin on this machine)
  # .tool-versions は asdf 専用。.ruby-version と Gemfile は rbenv と asdf（legacy_version_file = yes のとき）が読み、
  # 両方入っていれば PATH 上で最初の shim（管理外の ruby が先にあっても）の方が実際に使うのでそれで決め、
  # shim が無ければ入っている方
  if [ "$(basename "$1")" = ".tool-versions" ]; then echo "asdf"; return 0; fi
  case "$(first_ruby_shim)" in
    "$RBENV_ROOT"/shims/*) echo "rbenv" ;;
    "$ASDF_DIR"/shims/*) asdf_legacy_manager ;;
    *) installed_legacy_manager ;;
  esac
}

first_ruby_shim() { # -> the first rbenv/asdf ruby shim on PATH, or nothing
  # command -v ruby は最初に実行できる ruby で、管理外の ruby が先にあると shim を見ずに「入っている方」へ落ちる。
  # shim は版未選択で実行できなくてもピンを読むツールの順序は決めるので、which -a で先頭の shim を探す
  local p
  while IFS= read -r p; do
    case "$p" in "$RBENV_ROOT"/shims/* | "$ASDF_DIR"/shims/*) echo "$p"; return 0 ;; esac
  done < <(which -a ruby 2>/dev/null)
}

asdf_legacy_manager() { # -> "asdf" when asdf reads .ruby-version / Gemfile, else nothing (always returns 0)
  # asdf の既定は legacy_version_file = no で、その場合 .ruby-version は asdf のピンではない（asdf docs: configuration）
  if grep -qE '^[[:space:]]*legacy_version_file[[:space:]]*=[[:space:]]*yes' "${ASDF_CONFIG_FILE:-$HOME/.asdfrc}" 2>/dev/null; then
    echo "asdf"
  fi
}

installed_legacy_manager() { # -> rbenv if installed, else asdf if it reads legacy files, else nothing
  if command -v rbenv >/dev/null; then echo "rbenv"
  elif command -v asdf >/dev/null; then asdf_legacy_manager
  fi
}

pin_versions_of() { # $1=pin file -> one version per line
  # CRLF（Windows で編集）だと awk の最終フィールドに \r が残って x.y.z に見えなくなるので、読む前に落とす。
  # .ruby-version は tr -d '[:space:]' で既に落ちている
  case "$(basename "$1")" in
    .tool-versions) tr -d '\r' <"$1" | awk '$1 == "ruby" { sub(/#.*/, ""); for (i = 2; i <= NF; i++) print $i }' ;;
    Gemfile) gemfile_ruby_pin "$1" ;;
    *) head -1 "$1" | tr -d '[:space:]' | sed 's/^ruby-//' ;;
  esac
}

gemfile_ruby_pin() { # $1=Gemfile
  # 「ruby "3.3.0"」だけを拾う。「ruby file: ".ruby-version"」は .ruby-version 側で数えるので無視し、
  # 「~> 3.3」のような制約は x.y.z でないので後段で UNRESOLVED になる
  tr -d '\r' <"$1" | awk '$1 == "ruby" && $2 !~ /^file:/ { gsub(/["'"'"',]/, "", $2); print $2; exit }'
}

pin_install_state() { # $1=version $2=manager -> " (installed…)" / " (NOT installed)" / "" when it cannot be told
  local dir
  dir="$(pin_install_dir "$1" "$2")"
  [ -n "$dir" ] || return 0 # 管理ツールが無い、または値がパスにならないときは判定できないので、偽らずに何も出さない
  [ -d "$dir" ] || { echo " (NOT installed)"; return 0; }
  installed_note "$(install_dir_version "$2" "$dir")" "$1"
}

pin_install_dir() { # $1=version $2=manager -> install dir of that manager, or nothing
  # ピン値は .ruby-version の 1 行目そのままで、形式検証（is_exact_version）は判定段階（judge_rows）にある。
  # ../../x のような値でパスを組むとリポジトリ側の bin/ruby を実行してしまうので、単一のパス要素だけ受け付ける
  is_single_path_element "$1" || return 0
  case "$2" in
    rbenv) echo "$RBENV_ROOT/versions/$1" ;;
    asdf) echo "$ASDF_DIR/installs/ruby/$1" ;;
  esac
}

is_single_path_element() { # $1=name -> true for a plain directory entry name (rbenv's versions/ link names such as current pass)
  case "$1" in "" | . | .. | */*) return 1 ;; esac
}

installed_note() { # $1=what the install dir runs ("" / incomplete / x.y.z) $2=pinned version
  # ディレクトリ名が版でもリンク先は別の版であり得る。ピン行の STATUS はピンの値のままで、実体は rbenv/asdf の行が判定する
  if [ -z "$1" ]; then echo " (installed, but bin/ruby does not run)"
  elif [ "$1" = incomplete ]; then echo " (installed, but asdf marks it incomplete)"
  elif [ "$1" = "$2" ]; then echo " (installed)"
  else echo " (installed, runs $1)"
  fi
}

discover_args() {
  local v
  for v in "$@"; do
    printf 'arg\t%s\tcommand-line argument\n' "${v#ruby-}"
  done
}

# ---------- judgement ----------

is_exact_version() { [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

version_lt() { # $1 < $2
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]
}

line_releases() { # $1=minor(x.y) -> x.y.z releases of the line, newest first
  # releases.yml は系列ごとにまとまっていて日付順ではないので、ここで並べ直す。preview/rc は x.y.z でないので外れる
  jq -r --arg m "$1" '
    .[] | .version | tostring
    | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$") and (split(".")[0:2] | join(".")) == $m)' "$RELEASES_JSON" |
    sort -rV
}

line_latest() { # $1=minor
  local v
  v="$(line_releases "$1" | head -1)"
  echo "${v:--}"
}

post_path_of() { # $1=version -> news post path or empty
  jq -r --arg v "$1" '.[] | select((.version | tostring) == $v) | .post // empty' "$RELEASES_JSON" | head -1
}

fetch_post() { # $1=post path $2=dest
  if ! curl -fsSL --max-time 30 "$NEWS_BASE$1" -o "$2"; then
    echo "ERROR: failed to fetch $NEWS_BASE$1" >&2
    exit 2
  fi
}

post_body() { # $1=html $2=version $3=dest(body only) $4=url for messages
  # 200 で別ページ（ログイン画面・プロキシ）が返ると定型句が無く OUTDATED に化けるので、見出しで対象の告知か確かめる。
  # 「Ruby 4.0.3」の部分一致だと 4.0.30 の記事が通るため、<title> の全体で比べる。
  # 告知の体裁でない、終端が無い、または本文に文章が無ければレイアウト変更とみなし、黙って OUTDATED にしない
  post_is_announcement "$1" "$2" && extract_body "$1" "$3" && has_body_text "$3" && return 0
  echo "ERROR: unexpected content from $4 (not the announcement for $2, no end of the article, or no paragraph with text)" >&2
  exit 2
}

post_is_announcement() { # $1=html $2=version
  grep -qF "<title>Ruby $2 Released" "$1" && grep -qF '<div id="content">' "$1"
}

extract_body() { # $1=html $2=dest(body only) -> false when no end marker follows the body
  # 記事末尾の Recent News は他記事の抜粋（security fixes を含み得る）を出すので、本文 <div id="content"> から
  # 最初の <section までに切り詰める（行に依存しないよう 1 行にしてから切る）。
  # 本文の終端は記事の閉じ </article> で、本文の後に要る（_layouts/news_post.html: content → Recent News の <section →
  # </article>。フッターは外）。<section を終端の候補にすると、フッター内の <section でも揃ったことになり、
  # 空の本文がフッターの段落で本文ありに化ける
  tr '\n' ' ' <"$1" | sed -E 's/.*<div id="content">//' >"$2.rest"
  grep -qF '</article>' "$2.rest" || return 1
  sed -E 's/<\/article>.*//; s/<section .*//' "$2.rest" >"$2"
}

has_body_text() { # $1=body html -> true when some paragraph has text
  # 告知は Markdown 生成でリード文「Ruby X has been released.」が必ず <p> になる。見出しだけ・空の <p></p> を本文ありにしない
  # （本文全体からタグを除く方式だと <h1> の文字で通る。段落単位の非貪欲一致は sed に無いので、必須ツールの ruby で見る）。
  # &nbsp; のような文字参照は空白を表し得るので、デコードせず参照ごと除いてから文字が残るかを見る（リード文は参照だけでは書けない）
  "$SYSTEM_RUBY" -e 'exit File.read(ARGV[0], encoding: "UTF-8").scrub.scan(%r{<p[ >].*?</p>}m).any? { |p| p.gsub(/<[^>]*>|&[#\w]+;/, "") =~ /\S/ }' "$1"
}

post_mentions_security() { # $1=version
  # releases.yml にセキュリティリリースのフラグが無いので、告知本文の定型句で判別する。
  # 告知の無いリリースは security かどうか判定できず、見送ると黙って OUTDATED に化けるので止める
  local path html="$POSTS_DIR/$1.html" body="$POSTS_DIR/$1.body"
  path="$(post_path_of "$1")"
  [ -n "$path" ] || { echo "ERROR: no announcement path for $1 in releases.yml" >&2; exit 2; }
  if [ ! -s "$body" ]; then
    fetch_post "$path" "$html"
    post_body "$html" "$1" "$body" "$NEWS_BASE$path"
  fi
  grep -qiE 'security fix|vulnerabilit|CVE-[0-9]' "$body"
}

security_fix_after() { # $1=version $2=minor -> newest security release newer than $1, or "-"
  local rel
  while IFS= read -r rel; do
    version_lt "$1" "$rel" || continue
    if post_mentions_security "$rel"; then
      echo "$rel"
      return 0
    fi
  done < <(line_releases "$2")
  echo "-"
}

line_status() { # $1=minor -> branches.yml status or empty
  jq -r --arg m "$1" '.[] | select((.name | tostring) == $m) | .status // empty' "$BRANCHES_JSON" | head -1
}

line_end_date() { # $1=minor -> eol_date, "~expected_eol_date", or "-"
  jq -r --arg m "$1" '
    .[] | select((.name | tostring) == $m)
    | (.eol_date // (if .expected_eol_date then "~" + .expected_eol_date else "-" end))' "$BRANCHES_JSON" | head -1
}

is_eol() { # $1=YYYY-MM-DD, "~YYYY-MM-DD"(expected) or "-"
  # 文字列比較だと bash の版とロケールで "~" の順序が変わり、予定日が過去扱いになるので数値で比べる
  [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && [ "${1//-/}" -lt "${TODAY//-/}" ]
}

is_behind() { [ "$2" != "-" ] && version_lt "$1" "$2"; }

behind_status() { # $1=security fix version or "-"
  if [ "$1" != "-" ]; then echo "NEEDS_UPDATE"; else echo "OUTDATED"; fi
}

judge_version() { # $1=version -> "STATUS<TAB>latest<TAB>fixed<TAB>end"
  local ver="$1" minor latest fixed="-" end status judged
  minor="${ver%.*}"
  latest="$(line_latest "$minor")"
  end="$(line_end_date "$minor")"
  status="$(line_phase "$ver" "$minor" "$end")"
  if [ "$status" = "EOL" ]; then
    # EOL 系列では同系列の最新を出さない。「ここまで上げればよい」と読めてしまうため
    latest="-"
  elif [ "$status" = "ACTIVE" ]; then
    # bash は $( ) の中で -e を解除するので、告知取得の exit 2 はここで拾わないと空文字のまま続行する
    judged="$(release_status "$ver" "$minor" "$latest")" || exit 2
    status="${judged%%	*}"
    fixed="${judged#*	}"
  fi
  printf '%s\t%s\t%s\t%s\n' "$status" "$latest" "$fixed" "${end:--}"
}

line_phase() { # $1=version $2=minor $3=end date -> UNKNOWN / EOL / ACTIVE
  # 一覧に無い番号は系列の保守状況を問わず UNKNOWN（系列ごと無い場合も含む）。EOL を先にすると typo が EOL に化けて
  # typo だと気づけず、最新より古い未掲載版を behind 扱いすると NEEDS_UPDATE に化ける
  if ! line_releases "$2" | grep -qx "$1"; then echo "UNKNOWN"
  elif [ "$(line_status "$2")" = "eol" ] || is_eol "$3"; then echo "EOL"
  else echo "ACTIVE"
  fi
}

release_status() { # $1=version $2=minor $3=latest -> "STATUS<TAB>fixed" for a listed version of an active line
  local fixed="-"
  if is_behind "$1" "$3"; then
    fixed="$(security_fix_after "$1" "$2")" || exit 2
    printf '%s\t%s\n' "$(behind_status "$fixed")" "$fixed"
  else printf 'OK\t-\n'
  fi
}

judge_rows() { # stdin: source,version,location -> + status,latest,fixed,end
  local src ver loc judged
  while IFS=$'\t' read -r src ver loc; do
    if is_exact_version "$ver"; then
      judged="$(judge_version "$ver")" || exit 2
      printf '%s\t%s\t%s\t%s\n' "$src" "$ver" "$loc" "$judged"
    else
      printf '%s\t%s\t%s\tUNRESOLVED\t-\t-\t-\n' "$src" "$ver" "$loc"
    fi
  done
}

# ---------- report ----------

render_table() { # $1=judged tsv
  {
    printf 'SOURCE\tVERSION\tSTATUS\tLATEST\tSECURITY_FIX\tLINE_EOL\tLOCATION\n'
    awk -F'\t' 'BEGIN { OFS = "\t" } { print $1, $2, $4, $5, $6, $7, $3 }' "$1"
  } | column -t -s $'\t'
}

rbenv_install_cmd() { # $1=version
  # ruby-build は versions/<ver>/bin があると既存扱いで止まる（対話なら確認、非対話なら exit 1。--force で上書き）。
  # 修正版が既に動くなら入れ直す必要は無く、別の版を指すリンクなら上書きではなく付け替えが要るので、
  # install コマンドをそのまま出さずに案内と分ける
  local v
  v="$(rbenv_existing_version "$1")"
  if [ "$v" = "$1" ]; then echo "already installed (versions/$1)"
  else echo "${v:+rename versions/$1 (runs $v) first, then }$(ruby_build_upgrade_prefix "$1")rbenv install $1"
  fi
}

rbenv_existing_version() { # $1=version -> what versions/<version>/bin/ruby runs ("?" when it does not run), or nothing when absent
  local v
  [ -d "$RBENV_ROOT/versions/$1/bin" ] || return 0
  v="$(version_dir_name "$RBENV_ROOT/versions/$1")"
  echo "${v:-?}"
}

ruby_build_upgrade_prefix() { # $1=version -> "brew upgrade ruby-build && " when ruby-build does not know the version
  grep -qx "$1" "$RUBY_BUILD_LIST" || printf 'brew upgrade ruby-build && '
}

rbenv_global_hint() { # $1=version dir $2=fixed -> " and rbenv global <fixed>" when $1 is the global
  # .ruby-version を直しても ~/.rbenv/version が旧版のままだとこの Mac の既定 Ruby は切り替わらない。
  # ~/.rbenv/version はディレクトリ名（シンボリックリンクなら current 等）なので、版番号ではなく名前で比べる
  local global
  global="$(head -1 "$RBENV_ROOT/version" 2>/dev/null || true)"
  if [ "$global" = "$(basename "$1")" ]; then printf ' and rbenv global %s' "$2"; fi
}

install_cmd() { # $1=version $2=manager (rbenv / asdf / "") -> install command for that manager
  case "$2" in
    rbenv) rbenv_install_cmd "$1" ;;
    asdf) asdf_install_cmd "$1" ;;
    *) echo "install $1" ;;
  esac
}

asdf_install_cmd() { # $1=version
  # .tool-versions は asdf 専用だが、asdf が無い Mac ではその手順を実行できない。別のツールで入れるかの判断は人に回す
  if command -v asdf >/dev/null; then echo "asdf install ruby $1"
  else echo "install $1 (asdf is not installed on this Mac; .tool-versions is read by asdf)"
  fi
}

remediation_for_update() { # $1=src $2=ver $3=fixed $4=loc
  case "$1" in
    homebrew:*) printf -- '- %s %s -> %s: brew upgrade %s\n' "$1" "$2" "$3" "${1#homebrew:}" ;;
    rbenv) printf -- '- rbenv %s -> %s: %s%s, then repoint .ruby-version files\n' "$2" "$3" "$(rbenv_install_cmd "$3")" "$(rbenv_global_hint "$4" "$3")" ;;
    asdf) printf -- '- asdf %s -> %s: %s, then update .tool-versions\n' "$2" "$3" "$(asdf_install_cmd "$3")" ;;
    pin | pin:*) printf -- '- %s -> %s: %s, then update the pin file\n' "$4" "$3" "$(install_cmd "$3" "${1#pin:}")" ;;
    *) printf -- '- %s %s -> %s: install the fixed version (%s)\n' "$1" "$2" "$3" "$4" ;;
  esac
}

print_actions() { # $1=judged tsv
  local src ver loc status latest fixed end
  while IFS=$'\t' read -r src ver loc status latest fixed end; do
    case "$status" in
      NEEDS_UPDATE) remediation_for_update "$src" "$ver" "$fixed" "$loc" ;;
      EOL) printf -- '- %s %s (%s): line %s ended %s, move to a supported line (see https://www.ruby-lang.org/en/downloads/branches/)\n' "$src" "$ver" "$loc" "${ver%.*}" "$end" ;;
      UNRESOLVED | UNKNOWN) printf -- '- %s has "%s" (%s), check manually\n' "$loc" "$ver" "$(manual_check_reason "$status" "$latest" "$src" "$ver")" ;;
    esac
  done <"$1"
}

manual_check_reason() { # $1=status $2=latest of the line ("-" when the line is unknown) $3=source $4=version
  local reason
  reason="$(discovered_state_reason "$3" "$4")"
  if [ -n "$reason" ]; then echo "$reason"
  elif [ "$1" = "UNRESOLVED" ]; then echo "not an exact x.y.z"
  elif [ "$2" = "-" ]; then echo "no such release line in releases.yml"
  else echo "not in releases.yml (unreleased or typo)"
  fi
}

discovered_state_reason() { # $1=source $2=version -> reason when VERSION is a state marker of a discovered runtime, else nothing
  # VERSION 列は引数やピンではユーザー入力なので、実体の状態の印（? / incomplete）は実体の行だけで読む。
  # 引数やピンに同じ文字列が来ても x.y.z でない値として扱う。? はパターンでは任意の 1 文字なので、エスケープして印そのものに合わせる
  case "$1:$2" in
    rbenv:\? | asdf:\? | PATH:\?) echo "ruby does not run" ;;
    asdf:incomplete) echo "asdf marks the install incomplete, rerun asdf install" ;;
  esac
}

count_status() { # $1=judged tsv $2..=statuses
  local f="$1"
  shift
  awk -F'\t' -v want=" $* " 'index(want, " " $4 " ") { n++ } END { print n + 0 }' "$f"
}

print_bundled_info() {
  # Apple 同梱の ruby は OS 更新で入れ替わるので判定結果は表示だけ（exit code に含めない）
  local rows="$WORKDIR/bundled.tsv"
  [ -x "$SYSTEM_RUBY" ] || return 0
  # 参考表示は設計上 exit code に含めないので、その告知取得の失敗（exit 2）で管理対象の結果（0/1）を消さない
  printf 'bundled\t%s\t%s\n' "$(ruby_version_of "$SYSTEM_RUBY")" "$SYSTEM_RUBY" | judge_rows >"$rows" ||
    { echo "WARNING: bundled ruby was not judged (see the error above)" >&2; return 0; }
  echo
  echo "== Bundled runtimes (informational, updated by Apple) =="
  render_table "$rows"
}

main() {
  require_tools curl jq "$SYSTEM_RUBY"
  SYSTEM_RUBY_REAL="$(ruby_executable_of "$SYSTEM_RUBY" || true)"
  fetch_yaml_as_json "$BRANCHES_URL" "$BRANCHES_JSON" 'type == "array" and length > 0 and (.[0] | has("status"))'
  fetch_yaml_as_json "$RELEASES_URL" "$RELEASES_JSON" 'type == "array" and length > 0 and (.[0] | has("version"))'
  load_ruby_build_definitions

  local judged="$WORKDIR/judged.tsv"
  {
    discover_homebrew
    discover_rbenv
    discover_path
    discover_asdf
    discover_pinned
    discover_args "$@"
  } | judge_rows >"$judged"

  echo "== Ruby runtimes and pins (as of $TODAY) =="
  render_table "$judged"
  echo
  echo "== Actions (not executed) =="
  if [ "$(count_status "$judged" NEEDS_UPDATE EOL UNRESOLVED UNKNOWN)" -eq 0 ]; then
    echo "- none"
  fi
  print_actions "$judged"
  print_bundled_info

  # 対処が要る事実（NEEDS_UPDATE / EOL）は点検が未完了でも確定しているので 1 を優先し、無ければ未完了を 2 で知らせる
  [ "$(count_status "$judged" NEEDS_UPDATE EOL)" -eq 0 ] || exit 1
  [ ! -s "$INCOMPLETE" ] || { echo "WARNING: check incomplete, see the warnings above" >&2; exit 2; }
}

main "$@"
