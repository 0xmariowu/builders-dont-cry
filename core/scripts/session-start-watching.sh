#!/usr/bin/env bash
# session-start-watching.sh — SessionStart hook
#
# Read project HANDOFF.md, look for `Watching: <repo>#<N>` lines,
# register them with the PR watch daemon.
#
# Searches in this order:
#   1. $HANDOFF_PATH (env override, used by tests)
#   2. $PWD/HANDOFF.md
#   3. ~/HANDOFF.md (only if $PWD has no HANDOFF)
#
# Format expected in HANDOFF.md:
#   Watching: example/repo#187
#   Watching: owner/repo#189
#   (multiple lines OK; format matches both `<repo>#<N>` and bare `<owner>/<repo>#<N>`)
#
# stdout: one registration summary line (or nothing if no registrations)
# exit: always 0 (silent on no-match)

set -uo pipefail

handoff=""
if [ -n "${HANDOFF_PATH:-}" ] && [ -f "$HANDOFF_PATH" ]; then
  handoff="$HANDOFF_PATH"
elif [ -f "$PWD/HANDOFF.md" ]; then
  handoff="$PWD/HANDOFF.md"
elif [ -f "$HOME/HANDOFF.md" ]; then
  handoff="$HOME/HANDOFF.md"
fi

[ -z "$handoff" ] && exit 0

# Find Watching: lines, extract <repo>#<N> tokens
matches=$(grep -E '^[[:space:]]*Watching:' "$handoff" 2>/dev/null \
          | grep -oE '[A-Za-z0-9._/-]+#[0-9]+' || true)

[ -z "$matches" ] && exit 0

register_script="${PR_WATCH_REGISTER_SCRIPT:-${BDC_HOME:-$HOME/.bdc}/scripts/watch-pr-register.sh}"
registered=0

while IFS= read -r token; do
  repo="${token%#*}"
  pr="${token##*#}"
  # If repo is bare name, prefix with default owner (github-user)
  case "$repo" in
    */*) ;;  # already owner/repo
    *) repo="github-user/$repo" ;;
  esac

  if bash "$register_script" "$repo" "$pr" "session-start handoff" >/dev/null 2>&1; then
    registered=$((registered + 1))
  fi
done <<< "$matches"

[ "$registered" -eq 0 ] && exit 0

echo "📍 SessionStart: registered ${registered} PR(s) from HANDOFF.md with watch daemon"

exit 0
