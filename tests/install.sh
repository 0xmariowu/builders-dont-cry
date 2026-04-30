#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

(
  cd "$tmp"
  HOME="$tmp/userdir" "$ROOT/install.sh" --target auto --scope project >/tmp/bdc-install.out
)

test -d "$tmp/.bdc/bin"
test -d "$tmp/.bdc/hand""offs"
test -d "$tmp/.bdc/evidence"
test -f "$tmp/.bdc/config.yaml"
test -L "$tmp/.bdc/bin/bdc"
grep -q "<!-- BEGIN BDC -->" "$tmp/CLAUDE.md"
grep -q "<!-- BEGIN BDC -->" "$tmp/AGENTS.md"
test -f "$tmp/.claude/settings.json"
grep -q "block-destructive.sh" "$tmp/.claude/settings.json"
grep -q "session-resume-prompt.sh" "$tmp/.claude/settings.json"
test -f "$tmp/.claude/skills/verify/SKILL.md"
test -f "$tmp/.claude/agents/verify-code-reviewer.md"
test -f "$tmp/.claude/commands/verify.md"
test -f "$tmp/.codex/skills/verify/SKILL.md"
test -f "$tmp/.codex/agents/verify-code-reviewer.md"
test -f "$tmp/.cursor/rules/bdc.mdc"
test ! -e "$tmp/userdir/.local/bin/bdc"

(
  cd "$tmp"
  ./.bdc/bin/bdc doctor >/tmp/bdc-installed-doctor.out
)
grep -q "mode quick-no-spend" /tmp/bdc-installed-doctor.out

(
  cd "$tmp"
  HOME="$tmp/userdir" "$ROOT/install.sh" --target auto --scope project --link >/tmp/bdc-install-link.out
)
test -L "$tmp/userdir/.local/bin/bdc"

if HOME="$tmp/user-home" "$ROOT/install.sh" --target auto --scope user >/tmp/bdc-user-install.out 2>/tmp/bdc-user-install.err; then
  printf 'install-test: user scope should require explicit confirmation\n' >&2
  exit 1
fi
grep -q "requires --dry-run first, then --confirm-user" /tmp/bdc-user-install.err

(
  cd "$tmp"
  HOME="$tmp/user-home" "$ROOT/install.sh" --target auto --scope user --confirm-user >/tmp/bdc-user-install-confirm.out
)
test -L "$tmp/user-home/.local/bin/bdc"

"$ROOT/uninstall.sh" --target "$tmp" >/tmp/bdc-uninstall.out
test ! -e "$tmp/.cursor/rules/bdc.mdc"
test ! -e "$tmp/.bdc/bin/bdc"
if grep -q "<!-- BEGIN BDC -->" "$tmp/CLAUDE.md"; then
  printf 'install-test: uninstall should remove CLAUDE BDC marker\n' >&2
  exit 1
fi
test ! -e "$tmp/.claude/skills/verify"
test ! -e "$tmp/.claude/agents/verify-code-reviewer.md"
test ! -e "$tmp/.claude/commands/verify.md"
test ! -e "$tmp/.codex/skills/verify"
test ! -e "$tmp/.codex/agents/verify-code-reviewer.md"

echo "install: ok"
