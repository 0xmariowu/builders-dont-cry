#!/usr/bin/env bash
# skill-lint.sh — compatibility wrapper for the official-compatible Claude Code skill frontmatter linter.
#
# Canonical standard:
#   ${BDC_HOME:-$HOME/.bdc}/standards/skill-frontmatter.md
#
# Historical note:
#   This command used to enforce an obsolete "name + description only" rule.
#   Claude Code now supports additional official fields such as when_to_use,
#   allowed-tools, context, paths, model, and hooks. Keep this wrapper so old
#   health checks and habits continue to work while delegating to the canonical
#   linter.

set -u

LINTER="${LINTER:-${BDC_HOME:-$HOME/.bdc}/scripts/skill-frontmatter-lint.sh}"

usage() {
  cat >&2 <<'USAGE'
usage: skill-lint.sh <skill-name|skill-dir|SKILL.md>
       skill-lint.sh --all
       skill-lint.sh --self-test
       skill-lint.sh --report-all
USAGE
}

if [ ! -x "$LINTER" ]; then
  echo "FAIL: canonical linter not executable: $LINTER" >&2
  exit 2
fi

case "${1:-}" in
  --self-test)
    exec bash "$LINTER" --self-test
    ;;
  --all)
    exec bash "$LINTER" --owned-only
    ;;
  --report-all)
    exec bash "$LINTER" --report-all
    ;;
  "")
    usage
    exit 2
    ;;
  *)
    exec bash "$LINTER" "$1"
    ;;
esac
