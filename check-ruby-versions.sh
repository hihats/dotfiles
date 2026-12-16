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
#   2 = 前提ツール不足、リリース情報または告知の取得失敗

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
  # realpath では shim（rbenv/asdf のスクリプト）が shim 自身に解決され、どの Ruby を選んだか分からない
  "$1" -e 'puts RbConfig.ruby' 2>/dev/null
}

discover_homebrew() {
  command -v brew >/dev/null || return 0
  HOMEBREW_NO_AUTO_UPDATE=1 brew list --versions 2>/dev/null |
    awk '$1 ~ /^ruby(@[0-9.]+)?$/ {
      # 3.4.13_1 の _1 は Homebrew 側のリビジョンで Ruby の版ではない
      for (i = 2; i <= NF; i++) { v = $i; sub(/_[0-9]+$/, "", v); printf "homebrew:%s\t%s\tbrew formula %s\n", $1, v, $1 }
    }'
}

discover_rbenv() {
  local dir="$RBENV_ROOT/versions" v
  [ -d "$dir" ] || return 0
  for v in "$dir"/*/; do
    [ -d "$v" ] || continue
    printf 'rbenv\t%s\t%s\n' "$(rbenv_version_name "$v")" "$v"
  done
}

rbenv_version_name() { # $1=version dir -> x.y.z
  # versions/ 直下はシンボリックリンクでもよい（rbenv README）ので、名前が版でなければ実体に聞く
  local name v
  name="$(basename "$1")"
  if is_exact_version "$name"; then echo "$name"; return 0; fi
  v="$(ruby_version_of "$1/bin/ruby")"
  echo "${v:-$name}"
}

discover_path() {
  # Homebrew / rbenv / asdf 配下に解決される ruby は他の関数で数え、Apple 同梱は参考表示に回すので除外し、
  # それ以外の経路（手動配置など）だけを拾う
  local bin ver real
  while IFS= read -r bin; do
    real="$(ruby_executable_of "$bin")" || continue
    is_managed_path "$real" && continue
    ver="$(ruby_version_of "$bin")" || continue
    printf 'PATH\t%s\t%s\n' "$ver" "$bin"
  done < <(which -a ruby 2>/dev/null | sort -u)
}

is_managed_path() { # $1=interpreter path
  is_brew_ruby_path "$1" || is_version_manager_path "$1" || is_system_ruby_path "$1"
}

is_brew_ruby_path() { # $1=path
  # prefix 全体を除外すると /usr/local/bin/ruby の手動配置（Intel Mac）まで消えるので、ruby formula の配下に限る
  local brew_prefix
  brew_prefix="$(brew --prefix 2>/dev/null || echo /nonexistent)"
  [[ "$1" == "$brew_prefix"/Cellar/ruby*/* ]] || [[ "$1" == "$brew_prefix"/opt/ruby*/* ]]
}

is_version_manager_path() { # $1=path
  [[ "$1" == "$RBENV_ROOT"/* ]] || [[ "$1" == "$ASDF_DIR"/installs/ruby/* ]]
}

is_system_ruby_path() { # $1=path
  [ "$1" = "$SYSTEM_RUBY" ] || [ "$1" = "${SYSTEM_RUBY_REAL:-/nonexistent}" ]
}

discover_asdf() {
  command -v asdf >/dev/null || return 0
  asdf plugin list 2>/dev/null | grep -qx ruby || return 0
  asdf list ruby 2>/dev/null | tr -d ' *' | sed '/^$/d' |
    awk '{ printf "asdf\t%s\tasdf:ruby\n", $1 }'
}

discover_pinned() {
  local f
  while IFS= read -r f; do
    emit_pin_from_file "$f"
  done < <(find "$PROJECT_ROOT" -maxdepth 3 \( -name .ruby-version -o -name .tool-versions -o -name Gemfile \) \
    -not -path '*/node_modules/*' -not -path '*/vendor/*' 2>/dev/null | sort)
}

emit_pin_from_file() { # $1=pin file
  local f="$1" ver
  # .tool-versions は 1 行に複数の版（フォールバック）を書けるので、1 版 1 行で回す。
  # 末尾改行の無い .ruby-version では read が最後の値で失敗するので、値が残っていれば回す
  while IFS= read -r ver || [ -n "$ver" ]; do
    [ -n "$ver" ] || continue
    printf 'pin\t%s\t%s %s\n' "$ver" "$f" "$(pin_install_state "$ver")"
  done < <(pin_versions_of "$f")
}

pin_versions_of() { # $1=pin file -> one version per line
  case "$(basename "$1")" in
    .tool-versions) awk '$1 == "ruby" { sub(/#.*/, ""); for (i = 2; i <= NF; i++) print $i }' "$1" ;;
    Gemfile) gemfile_ruby_pin "$1" ;;
    *) head -1 "$1" | tr -d '[:space:]' | sed 's/^ruby-//' ;;
  esac
}

gemfile_ruby_pin() { # $1=Gemfile
  # 「ruby "3.3.0"」だけを拾う。「ruby file: ".ruby-version"」は .ruby-version 側で数えるので無視し、
  # 「~> 3.3」のような制約は x.y.z でないので後段で UNRESOLVED になる
  awk '$1 == "ruby" && $2 !~ /^file:/ { gsub(/["'"'"',]/, "", $2); print $2; exit }' "$1"
}

pin_install_state() { # $1=version
  if [ -d "$RBENV_ROOT/versions/$1" ] || [ -d "$ASDF_DIR/installs/ruby/$1" ]; then
    echo "(installed)"
  else
    echo "(NOT installed)"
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

fetch_post() { # $1=post path $2=dest $3=version the post must announce
  if ! curl -fsSL --max-time 30 "$NEWS_BASE$1" -o "$2"; then
    echo "ERROR: failed to fetch $NEWS_BASE$1" >&2
    exit 2
  fi
  # 200 で別ページ（ログイン画面・プロキシ）が返ると定型句が無く OUTDATED に化けるので、そのバージョンの告知か確かめる
  if ! grep -qF "Ruby $3" "$2"; then
    echo "ERROR: unexpected content from $NEWS_BASE$1 (not the announcement for $3)" >&2
    exit 2
  fi
}

post_mentions_security() { # $1=version
  # releases.yml にセキュリティリリースのフラグが無いので、告知本文の定型句で判別する
  local path file="$POSTS_DIR/$1.html"
  path="$(post_path_of "$1")"
  [ -n "$path" ] || return 1
  [ -s "$file" ] || fetch_post "$path" "$file" "$1"
  grep -qiE 'security fix|vulnerabilit|CVE-[0-9]' "$file"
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
  local ver="$1" minor latest fixed="-" end status
  minor="${ver%.*}"
  latest="$(line_latest "$minor")"
  end="$(line_end_date "$minor")"
  if [ "$latest" = "-" ]; then status="UNKNOWN"
  elif [ "$(line_status "$minor")" = "eol" ] || is_eol "$end"; then
    # EOL 系列では同系列の最新を出さない。「ここまで上げればよい」と読めてしまうため
    status="EOL"; latest="-"
  elif is_behind "$ver" "$latest"; then
    # bash は $( ) の中で -e を解除するので、告知取得の exit 2 はここで拾わないと空文字のまま続行する
    fixed="$(security_fix_after "$ver" "$minor")" || exit 2
    status="$(behind_status "$fixed")"
  else status="$(release_known_status "$ver" "$minor")"
  fi
  printf '%s\t%s\t%s\t%s\n' "$status" "$latest" "$fixed" "${end:--}"
}

release_known_status() { # $1=version (not behind its line) $2=minor -> OK or UNKNOWN
  # 最新より大きい未公開番号（typo）を OK にしないため、一覧に実在することを確かめる
  if line_releases "$2" | grep -qx "$1"; then echo "OK"; else echo "UNKNOWN"; fi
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
  if grep -qx "$1" "$RUBY_BUILD_LIST"; then
    echo "rbenv install $1"
  else
    echo "brew upgrade ruby-build && rbenv install $1"
  fi
}

rbenv_global_hint() { # $1=ver $2=fixed -> " and rbenv global <fixed>" when $1 is the global
  # .ruby-version を直しても ~/.rbenv/version が旧版のままだとこの Mac の既定 Ruby は切り替わらない
  local global
  global="$(head -1 "$RBENV_ROOT/version" 2>/dev/null || true)"
  if [ "$global" = "$1" ]; then printf ' and rbenv global %s' "$2"; fi
}

install_cmd() { # $1=version -> install command for the manager on this machine
  if command -v rbenv >/dev/null; then rbenv_install_cmd "$1"
  elif command -v asdf >/dev/null; then echo "asdf install ruby $1"
  else echo "install $1"
  fi
}

remediation_for_update() { # $1=src $2=ver $3=fixed $4=loc
  case "$1" in
    homebrew:*) printf -- '- %s %s -> %s: brew upgrade %s\n' "$1" "$2" "$3" "${1#homebrew:}" ;;
    rbenv) printf -- '- rbenv %s -> %s: %s%s, then repoint .ruby-version files\n' "$2" "$3" "$(rbenv_install_cmd "$3")" "$(rbenv_global_hint "$2" "$3")" ;;
    asdf) printf -- '- asdf %s -> %s: asdf install ruby %s, then update .tool-versions\n' "$2" "$3" "$3" ;;
    pin) printf -- '- %s -> %s: %s, then update the pin file\n' "$4" "$3" "$(install_cmd "$3")" ;;
    *) printf -- '- %s %s -> %s: install the fixed version (%s)\n' "$1" "$2" "$3" "$4" ;;
  esac
}

print_actions() { # $1=judged tsv
  local src ver loc status latest fixed end
  while IFS=$'\t' read -r src ver loc status latest fixed end; do
    case "$status" in
      NEEDS_UPDATE) remediation_for_update "$src" "$ver" "$fixed" "$loc" ;;
      EOL) printf -- '- %s %s (%s): line %s ended %s, move to a supported line (see https://www.ruby-lang.org/en/downloads/branches/)\n' "$src" "$ver" "$loc" "${ver%.*}" "$end" ;;
      UNRESOLVED | UNKNOWN) printf -- '- %s has "%s" (%s), check manually\n' "$loc" "$ver" "$(manual_check_reason "$status" "$latest")" ;;
    esac
  done <"$1"
}

manual_check_reason() { # $1=status $2=latest of the line ("-" when the line is unknown)
  if [ "$1" = "UNRESOLVED" ]; then echo "not an exact x.y.z"
  elif [ "$2" = "-" ]; then echo "no such release line in releases.yml"
  else echo "not in releases.yml (unreleased or typo)"
  fi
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
  printf 'bundled\t%s\t%s\n' "$(ruby_version_of "$SYSTEM_RUBY")" "$SYSTEM_RUBY" | judge_rows >"$rows"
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

  [ "$(count_status "$judged" NEEDS_UPDATE EOL)" -eq 0 ]
}

main "$@"
