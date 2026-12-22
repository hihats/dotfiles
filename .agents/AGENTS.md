# AGENTS.md

This file provides guidance to Code Agents (Claude Code, Codex CLI) when working with code in this machine globally.

## Must
### Coding
- Always plan mode
- When requested to conduct an investigation, always consult official documentation first and ensure that the source is cited at the end of the findings.
- Write
  * In code, write How
  * In test code, write What
  * In commit logs, write Why(For changes only)
  * In code comments, write Why not
- Keep the Cyclomatic Complexity within 5
- For every function/class you write or modify, assess cohesion (single responsibility) and coupling (dependencies on other modules/classes); flag and justify when either looks poor

### Design and Planning
- Product Backlog Items must satisfy INVEST; tasks must satisfy SMART. Use the `invest` skill when creating, splitting, or reviewing them

### General
- Check to see if there are any inconsistencies with previous conversations, and if there are, be honest about them
- At the end of the response, explicitly state whether there were any signs of sycophancy

## Recommend
> Note: These are personal guidelines, not official recommendations.
- Content intended for humans should be written in README
- Content intended for both humans and AI should be written in both README & AGENTS.md (CLAUDE.md)
  * However, vary the level of detail

  - README: Human-facing details (usage, concrete examples, background explanation)
  - CLAUDE.md: Only the key points AI needs to make work decisions

  For example, Rate Limits should be documented in both CLAUDE.md and README.
  However, for README, a high-level explanation like "these limitations exist" is sufficient,
  while CLAUDE.md needs implementation-level details like "use this sleep value when writing code"

## Toolchain
### Python
- pyenv is the global Python (bare `python` outside projects); uv is the per-project tool. They coexist by design — do not propose removing pyenv or changing its global settings
- Inside a uv project, run via `uv run` or the direnv-activated `.venv`. Never `pip install` into the global interpreter
- Leave uv's Python to uv's own managed installations; do not set `python-preference`, `uv python pin --global`, or `uv python install --default`
- When creating a uv project, add `.envrc` containing `layout uv` (defined in `.config/direnv/direnvrc`) so bare `python` resolves to `.venv` instead of a pyenv shim

### Node
- Homebrew `node` is the global Node; nodenv serves only directories with a `.node-version`. They coexist by design — keep `nodenv global` at `system` and do not propose replacing one with the other

### Ruby
- rbenv is the only Ruby manager (global set in `~/.rbenv/version`). `/usr/bin/ruby` is Apple's and is used only for one-liners that need nothing beyond the macOS stdlib (e.g. YAML to JSON); do not propose Homebrew `ruby`

## Tool-specific rules
- Shared rules (tool-neutral, e.g. `claims.md` on separating code / record / inference) live in this repo's `.agents/rules/`. Claude Code reads them through symlinks in `~/.claude/rules/`; Codex has no rules directory, so a `SessionStart` hook prints `~/.codex/instructions/*.md` (symlinks to the same files) into context
- Claude Code: tool-specific instructions live in `~/.claude/rules/` (managed in this repo's `.claude/rules/`), e.g. `worktree.md` for when to use `EnterWorktree` vs `git worktree add`. They load every session alongside this file
- Claude Code: `~/github/hihats/CLAUDE.md` (this repo's `.claude/github-hihats.CLAUDE.md`) holds instructions that apply only under `~/github/hihats/`, e.g. the Codex review loop for PRs. A parent-directory `CLAUDE.md` is the only documented way to scope by directory; Codex does not read it. An AGENTS-only repository under `~/github/hihats/` needs a one-line `CLAUDE.md` containing `@AGENTS.md`, because that parent `CLAUDE.md` turns off the default AGENTS.md fallback; propose it when missing
- Codex CLI: `~/.codex/AGENTS.md` links to `.agents/AGENTS.md`; `~/.codex/config.toml`, `hooks.json` and `rules/dotfiles.rules` link into this repo's `codex/` (not `.codex/`, which Codex would also load as a project layer). Plan mode is `/plan` (per session, no config default). Hooks need a one-time trust via `/hooks`. Command policy is `rules/dotfiles.rules`; `allow` rules run outside the sandbox; no git subcommand is allowed because git can execute commands from arguments (`git pull --upload-pack`), hooks (`git switch`) or config (`git add` filters, and `~/.gitconfig` is this repo's file). `git push` always prompts. The sandbox has no network, so pushes and installs ask for escalation. There is no equivalent of Claude's Read/Edit deny for secrets, so do not open `.env`, credentials or keys
