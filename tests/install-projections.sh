#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

printf '# Existing Claude Rules\n\nKeep this line.\n' > "$tmp/CLAUDE.md"
printf '# Existing Codex Rules\n\nKeep this line.\n' > "$tmp/AGENTS.md"

"$ROOT/core/scripts/install-projections.sh" "$tmp" >/dev/null

grep -q "Keep this line." "$tmp/CLAUDE.md"
grep -q "<!-- BEGIN BDC -->" "$tmp/CLAUDE.md"
grep -q "Keep this line." "$tmp/AGENTS.md"
grep -q "<!-- BEGIN BDC -->" "$tmp/AGENTS.md"
test -f "$tmp/.cursor/rules/bdc.mdc"

"$ROOT/core/scripts/install-projections.sh" "$tmp" >/dev/null
count="$(grep -c "<!-- BEGIN BDC -->" "$tmp/CLAUDE.md")"
test "$count" = "1"

echo "install-projections: ok"
