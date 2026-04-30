#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
git -C "$tmp" config user.email "bdc@example.com"
git -C "$tmp" config user.name "BDC Test"
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

plan="$tmp/plan.md"
sed "s#target_root: .#target_root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan"

if "$ROOT/bin/bdc" plan check-review --plan "$plan" >/tmp/bdc-plan-check.out 2>/tmp/bdc-plan-check.err; then
  printf 'pre-approval-review: expected missing review failure\n' >&2
  exit 1
fi

"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE --summary "fixture approval" >/tmp/bdc-plan-review.out
"$ROOT/bin/bdc" plan check-review --plan "$plan" | grep -q "approved"

perl -0pi -e 's/- \\[ \\] F001\\.S1/- [x] F001.S1/' "$plan"
"$ROOT/bin/bdc" plan check-review --plan "$plan" | grep -q "approved"

printf '\nChanged scope.\n' >> "$plan"
if "$ROOT/bin/bdc" plan check-review --plan "$plan" >/tmp/bdc-plan-check-stale.out 2>/tmp/bdc-plan-check-stale.err; then
  printf 'pre-approval-review: expected stale review failure\n' >&2
  exit 1
fi

printf 'pre-approval-review: ok\n'
