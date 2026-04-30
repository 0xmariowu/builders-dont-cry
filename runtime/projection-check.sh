#!/usr/bin/env bash
set -euo pipefail

root="${1:-.}"

if [ ! -f "$root/core/kernel.md" ]; then
  printf 'projection-check: missing core/kernel.md\n' >&2
  exit 1
fi

for file in adapters/claude-code/CLAUDE.md adapters/codex/AGENTS.md adapters/cursor/bdc.mdc; do
  if [ ! -f "$root/$file" ]; then
    printf 'projection-check: missing %s\n' "$file" >&2
    exit 1
  fi
  if ! grep -q '<!-- BEGIN BDC -->' "$root/$file" || ! grep -q '<!-- END BDC -->' "$root/$file"; then
    printf 'projection-check: missing BDC marker block in %s\n' "$file" >&2
    exit 1
  fi
done

printf 'projection-check: ok\n'
