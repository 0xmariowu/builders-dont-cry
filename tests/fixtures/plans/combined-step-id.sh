#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" plan lint "$ROOT/tests/fixtures/plans/valid-plan.md"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp "$ROOT/tests/fixtures/plans/valid-plan.md" "$tmp/bare.md"
perl -0pi -e 's/F001\.S1/S1/g' "$tmp/bare.md"

if "$ROOT/bin/bdc" plan lint "$tmp/bare.md" >/dev/null 2>&1; then
  echo "combined-step-id: expected bare id rejection" >&2
  exit 1
fi

echo "combined-step-id: ok"
