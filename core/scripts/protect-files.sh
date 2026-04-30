#!/bin/bash
# protect-files.sh — PreToolUse hook: block edits to lockfiles and .git internals
#
# Matcher: Edit, Write (runs on all edit/write calls)
# Extracts file_path from JSON stdin, checks against protected patterns.
# Exit 0 = allow, Exit 2 = block.

INPUT=$(cat 2>/dev/null || true)

# Extract file_path from JSON tool input
FILE_PATH=$(echo "$INPUT" | sed -n 's/.*"file_path"[ ]*:[ ]*"\([^"]*\)".*/\1/p' | head -1)

if [ -z "$FILE_PATH" ]; then
  exit 0  # Can't parse, fail open
fi

# Lockfiles — must use package manager, never edit directly
case "$FILE_PATH" in
  *pnpm-lock.yaml|*package-lock.json|*yarn.lock|*bun.lock|*Gemfile.lock|*poetry.lock|*Cargo.lock)
    echo "[BLOCKED] Cannot edit lockfile directly. Use the package manager instead." >&2
    exit 2
    ;;
esac

# .git internals — never touch
case "$FILE_PATH" in
  */.git/*|.git/*)
    echo "[BLOCKED] Cannot edit .git internals." >&2
    exit 2
    ;;
esac

exit 0
