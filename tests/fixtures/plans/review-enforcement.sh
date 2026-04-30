#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
git -C "$tmp" config user.email "bdc@example.com"
git -C "$tmp" config user.name "BDC Test"
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

plan="$tmp/plan.md"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan"
perl -0pi -e 's#test -f examples/fixture.txt#test -f README.md#' "$plan"

if "$ROOT/bin/bdc" execute --plan "$plan" --step F001.S1 >/tmp/bdc-unreviewed-execute.out 2>/tmp/bdc-unreviewed-execute.err; then
  printf 'review-enforcement: execute should reject unreviewed plans\n' >&2
  exit 1
fi
grep -q "no review for plan hash" /tmp/bdc-unreviewed-execute.err

if "$ROOT/bin/bdc" autoloop --plan "$plan" >/tmp/bdc-unreviewed-autoloop.out 2>/tmp/bdc-unreviewed-autoloop.err; then
  printf 'review-enforcement: autoloop should reject unreviewed plans\n' >&2
  exit 1
fi
grep -q "no review for plan hash" /tmp/bdc-unreviewed-autoloop.err

"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE >/dev/null
"$ROOT/bin/bdc" execute --plan "$plan" --step F001.S1 >/tmp/bdc-reviewed-execute.out
grep -q "verify command exited 0" /tmp/bdc-reviewed-execute.out

printf 'review-enforcement: ok\n'
