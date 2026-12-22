# /bin/bash

set -e

ln -sf ~/github/hihats/dotfiles/.bash_profile ~/.bash_profile
ln -sf ~/github/hihats/dotfiles/.bashrc ~/.bashrc
ln -sf ~/github/hihats/dotfiles/.zshenv ~/.zshenv
ln -sf ~/github/hihats/dotfiles/.zshrc ~/.zshrc
ln -sf ~/github/hihats/dotfiles/.vimrc ~/.vimrc
mkdir -p -m 700 ~/.ssh
ln -sf ~/github/hihats/dotfiles/.ssh/config ~/.ssh/config
ln -sf ~/github/hihats/dotfiles/.gitconfig ~/.gitconfig
ln -sf ~/github/hihats/dotfiles/.gitignore_global ~/.gitignore_global
ln -sf ~/github/hihats/dotfiles/.finicky.js ~/.finicky.js
ln -sf ~/github/hihats/dotfiles/.npmrc ~/.npmrc
mkdir -p ~/.claude
ln -sf ~/github/hihats/dotfiles/.claude/settings.json ~/.claude/settings.json
mkdir -p ~/.agents
ln -sf ~/github/hihats/dotfiles/.agents/AGENTS.md ~/.agents/AGENTS.md
# ~/.claude/CLAUDE.md is a regular file, not a symlink, so Claude-only global instructions can be
# added next to the import without Codex (which reads ~/.codex/AGENTS.md -> the same file) seeing them.
# Cowork does not read ~/.claude/CLAUDE.md at all, so it is not a reason either way. An existing file is
# kept and only the import line is added if missing; a leftover symlink is removed first, because
# `>>` would write through it into AGENTS.md.
[ -L ~/.claude/CLAUDE.md ] && rm ~/.claude/CLAUDE.md
# Append rather than overwrite: an existing file may hold Claude-only instructions.
# `grep -qxF` keeps the run idempotent; the newline guard avoids gluing onto a last line without one.
[ -f ~/.claude/CLAUDE.md ] || : > ~/.claude/CLAUDE.md
if ! grep -qxF '@~/.agents/AGENTS.md' ~/.claude/CLAUDE.md; then
  [ ! -s ~/.claude/CLAUDE.md ] || [ -z "$(tail -c1 ~/.claude/CLAUDE.md)" ] || printf '\n' >> ~/.claude/CLAUDE.md
  printf '@~/.agents/AGENTS.md\n' >> ~/.claude/CLAUDE.md
fi
mkdir -p ~/.claude/skills
ln -sfn ~/github/hihats/dotfiles/.agents/skills/invest ~/.claude/skills/invest
mkdir -p ~/.claude/rules
ln -sf ~/github/hihats/dotfiles/.claude/rules/worktree.md ~/.claude/rules/worktree.md
ln -sf ~/github/hihats/dotfiles/.agents/rules/claims.md ~/.claude/rules/claims.md
# ~/github/hihats/ 配下だけに効かせる Claude 専用の指示。~/.claude/rules/ は全プロジェクトに効き、paths: は
# 作業ディレクトリ相対で Read/Edit したファイルに照合されるため、ディレクトリツリーで絞れない。親ディレクトリの
# CLAUDE.md は配下のどの cwd からも読まれる（code.claude.com/docs/en/memory）。
# ~/github/hihats は作らない: この script の source はすべてその配下にあり、無ければ script 自体が成立しない
# 手書きの CLAUDE.md や、dotfiles 外の指示を指す symlink が既にあれば、黙って消したり張り替えたりせずにこのリンクだけ飛ばす
# （~/.claude/CLAUDE.md と同じく失敗にはしない。途中で exit すると以降の Claude hook・Codex・Neovim・direnv のリンクが張られない）。
# 張るのは、無いときと、既にこの repo のファイルを指す symlink（張り直し）のときだけ。
# ディレクトリへの symlink だと -f だけでは辿って中に作るので -n で symlink 自体を置き換える。
# ln の失敗（親ディレクトリが書けない等）を || で警告にして続行するのは、set -e で以降のリンクが止まるため。
# -ef も見るのは相対パスの symlink を未管理扱いしないため。文字列比較も残すのは source が一時的に無くても管理下の link を受け入れるため
managed_or_absent() {
  { [ ! -e "$2" ] && [ ! -L "$2" ]; } || { [ -L "$2" ] && { [ "$(readlink "$2")" = "$1" ] || [ "$2" -ef "$1" ]; }; }
}
src=~/github/hihats/dotfiles/.claude/github-hihats.CLAUDE.md
dst=~/github/hihats/CLAUDE.md
if managed_or_absent "$src" "$dst"; then
  ln -sfn "$src" "$dst" || echo "WARNING: could not link $dst (parent not writable?); left as is, continuing" >&2
else
  echo "WARNING: $dst exists and is not managed by dotfiles; left as is. Merge it into .claude/github-hihats.CLAUDE.md, move it away (mv), then rerun" >&2
fi
mkdir -p ~/.claude/hooks
ln -sf ~/github/hihats/dotfiles/.claude/hooks/inject-review-practices.sh ~/.claude/hooks/inject-review-practices.sh

# Codex CLI: same AGENTS.md as Claude; tool-neutral skills/rules live in .agents/
# Sources live in codex/, not .codex/: Codex loads <repo>/.codex/ as a trusted project layer
# on top of ~/.codex/, so the symlinked files would be read twice when working in this repo.
mkdir -p ~/.codex/rules ~/.codex/instructions ~/.agents/skills
ln -sf ~/github/hihats/dotfiles/.agents/AGENTS.md ~/.codex/AGENTS.md
ln -sf ~/github/hihats/dotfiles/codex/config.toml ~/.codex/config.toml
ln -sf ~/github/hihats/dotfiles/codex/hooks.json ~/.codex/hooks.json
ln -sf ~/github/hihats/dotfiles/codex/rules/dotfiles.rules ~/.codex/rules/dotfiles.rules
ln -sf ~/github/hihats/dotfiles/.agents/rules/claims.md ~/.codex/instructions/claims.md
ln -sfn ~/github/hihats/dotfiles/.agents/skills/invest ~/.agents/skills/invest

# Neovim
mkdir -p ~/.config
ln -sfn ~/github/hihats/dotfiles/.config/nvim ~/.config/nvim

# direnv
ln -sfn ~/github/hihats/dotfiles/.config/direnv ~/.config/direnv
