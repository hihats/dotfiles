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
#   2 = 前提ツール不足またはリリース情報の取得失敗

set -euo pipefail

BRANCHES_URL="${RUBY_BRANCHES_URL:-https://raw.githubusercontent.com/ruby/www.ruby-lang.org/master/_data/branches.yml}"
RELEASES_URL="${RUBY_RELEASES_URL:-https://raw.githubusercontent.com/ruby/www.ruby-lang.org/master/_data/releases.yml}"
NEWS_BASE="${RUBY_NEWS_BASE:-https://www.ruby-lang.org}"
PROJECT_ROOT="${RUBY_CHECK_PROJECT_ROOT:-$HOME/github}"
RBENV_ROOT="${RBENV_ROOT:-$HOME/.rbenv}"
SYSTEM_RUBY=/usr/bin/ruby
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
    printf 'rbenv\t%s\t%s\n' "$(basename "$v")" "$v"
  done
}

discover_path() {
  # Homebrew / rbenv 配下に解決される ruby は上の2関数で数え、Apple 同梱は参考表示に回すので除外し、
  # それ以外の経路（手動配置など）だけを拾う
  local bin ver real
  while IFS= read -r bin; do
    real="$(realpath "$bin" 2>/dev/null || echo "$bin")"
    is_managed_path "$real" && continue
    ver="$(ruby_version_of "$bin")" || continue
    printf 'PATH\t%s\t%s\n' "$ver" "$bin"
  done < <(which -a ruby 2>/dev/null | sort -u)
}

is_managed_path() { # $1=resolved path
  local brew_prefix
  brew_prefix="$(brew --prefix 2>/dev/null || echo /nonexistent)"
  [[ "$1" == "$brew_prefix"/* ]] || [[ "$1" == "$RBENV_ROOT"/* ]] || [ "$1" = "$SYSTEM_RUBY" ]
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
  case "$(basename "$f")" in
    .tool-versions) ver="$(awk '$1 == "ruby" { print $2 }' "$f")" ;;
    Gemfile) ver="$(gemfile_ruby_pin "$f")" ;;
    *) ver="$(head -1 "$f" | tr -d '[:space:]' | sed 's/^ruby-//')" ;;
  esac
  if [ -n "$ver" ]; then
    printf 'pin\t%s\t%s %s\n' "$ver" "$f" "$(pin_install_state "$ver")"
  fi
}

gemfile_ruby_pin() { # $1=Gemfile
  # 「ruby "3.3.0"」だけを拾う。「ruby file: ".ruby-version"」は .ruby-version 側で数えるので無視し、
  # 「~> 3.3」のような制約は x.y.z でないので後段で UNRESOLVED になる
  awk '$1 == "ruby" && $2 !~ /^file:/ { gsub(/["'"'"',]/, "", $2); print $2; exit }' "$1"
}

pin_install_state() { # $1=version
  if [ -d "$RBENV_ROOT/versions/$1" ]; then echo "(installed)"; else echo "(NOT installed)"; fi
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

post_mentions_security() { # $1=version
  # releases.yml にセキュリティリリースのフラグが無いので、告知本文の定型句で判別する
  local path file="$POSTS_DIR/$1.html"
  path="$(post_path_of "$1")"
  [ -n "$path" ] || return 1
  [ -s "$file" ] || fetch_post "$path" "$file"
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
    fixed="$(security_fix_after "$ver" "$minor")"
    status="$(behind_status "$fixed")"
  else status="OK"
  fi
  printf '%s\t%s\t%s\t%s\n' "$status" "$latest" "$fixed" "${end:--}"
}

judge_rows() { # stdin: source,version,location -> + status,latest,fixed,end
  local src ver loc
  while IFS=$'\t' read -r src ver loc; do
    if is_exact_version "$ver"; then
      printf '%s\t%s\t%s\t%s\n' "$src" "$ver" "$loc" "$(judge_version "$ver")"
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

remediation_for_update() { # $1=src $2=ver $3=fixed $4=loc
  case "$1" in
    homebrew:*) printf -- '- %s %s -> %s: brew upgrade %s\n' "$1" "$2" "$3" "${1#homebrew:}" ;;
    rbenv) printf -- '- rbenv %s -> %s: %s, then repoint .ruby-version files\n' "$2" "$3" "$(rbenv_install_cmd "$3")" ;;
    pin) printf -- '- %s -> %s: %s, then update the pin file\n' "$4" "$3" "$(rbenv_install_cmd "$3")" ;;
    *) printf -- '- %s %s -> %s: install the fixed version (%s)\n' "$1" "$2" "$3" "$4" ;;
  esac
}

print_actions() { # $1=judged tsv
  local src ver loc status latest fixed end
  while IFS=$'\t' read -r src ver loc status latest fixed end; do
    case "$status" in
      NEEDS_UPDATE) remediation_for_update "$src" "$ver" "$fixed" "$loc" ;;
      EOL) printf -- '- %s %s (%s): line %s ended %s, move to a supported line (see https://www.ruby-lang.org/en/downloads/branches/)\n' "$src" "$ver" "$loc" "${ver%.*}" "$end" ;;
      UNRESOLVED | UNKNOWN) printf -- '- %s has "%s" (%s), check manually\n' "$loc" "$ver" "$(manual_check_reason "$status")" ;;
    esac
  done <"$1"
}

manual_check_reason() { # $1=status
  case "$1" in
    UNRESOLVED) echo "not an exact x.y.z" ;;
    *) echo "no such release line in releases.yml" ;;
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
  printf 'bundled\t%s\t%s\n' "$(ruby_version_of "$SYSTEM_RUBY")" "$SYSTEM_RUBY" | judge_rows >"$rows"
  echo
  echo "== Bundled runtimes (informational, updated by Apple) =="
  render_table "$rows"
}

main() {
  require_tools curl jq "$SYSTEM_RUBY"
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
