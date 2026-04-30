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

"$ROOT/bin/bdc" completion-claim --root "$tmp" --claim "I am thinking about options" >/tmp/bdc-claim-discussion.out
grep -q "no completion claim" /tmp/bdc-claim-discussion.out

if "$ROOT/bin/bdc" completion-claim --root "$tmp" --claim "done" >/tmp/bdc-claim-no-evidence.out 2>/tmp/bdc-claim-no-evidence.err; then
  printf 'completion-claim: expected completion claim without evidence to fail\n' >&2
  exit 1
fi
grep -q "requires evidence" /tmp/bdc-claim-no-evidence.err

plan="$tmp/plan.md"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan"
perl -0pi -e 's#test -f examples/fixture.txt#test -f README.md#' "$plan"
"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE >/dev/null
"$ROOT/bin/bdc" execute --plan "$plan" --step F001.S1 >/dev/null
"$ROOT/bin/bdc" completion-claim --root "$tmp" --claim "done" >/tmp/bdc-claim-ok.out
grep -q "completion-claim-guard: ok" /tmp/bdc-claim-ok.out

printf 'completion-claim: ok\n'
