#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/core/scripts/route-dataset-check.py" \
  --intent "$ROOT/tests/fixtures/routing/intents.jsonl" \
  --use-bdc "$ROOT/tests/fixtures/routing/use-bdc.jsonl" \
  --skill-hint "$ROOT/tests/fixtures/routing/skill-trigger-hints.jsonl"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

printf '{"prompt":"relationship advice","workflow":"ship"}\n' > "$tmp/bad-intents.jsonl"
if "$ROOT/core/scripts/route-dataset-check.py" --intent "$tmp/bad-intents.jsonl" >/dev/null 2>&1; then
  printf 'dataset-contract: expected mismatch to fail\n' >&2
  exit 1
fi

printf 'dataset-contract: ok\n'
