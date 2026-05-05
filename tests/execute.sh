#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

plan="$tmp/plan.md"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan"
perl -0pi -e 's#test -f examples/fixture.txt#test -f README.md#' "$plan"
"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE >/dev/null

BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" execute --plan "$plan" --step F001.S1 >/tmp/bdc-execute.out
grep -q "verify command exited 0" /tmp/bdc-execute.out
test -f "$tmp/.bdc/evidence/evidence.jsonl"
grep -q '"step_id": "F001.S1"' "$tmp/.bdc/evidence/evidence.jsonl"

perl -0pi -e 's#test -f README.md#test -f missing.txt#' "$plan"
"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE >/dev/null
if BDC_HOME="$tmp/.bdc" "$ROOT/bin/bdc" execute --plan "$plan" --step F001.S1 >/tmp/bdc-execute-fail.out 2>/tmp/bdc-execute-fail.err; then
  echo "execute-test: expected verify failure" >&2
  exit 1
fi
grep -q '"exit_code": 1' "$tmp/.bdc/evidence/evidence.jsonl"

echo "execute: ok"
