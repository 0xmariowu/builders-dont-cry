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
mkdir -p "$tmp/.bdc/plans"

plan="$tmp/.bdc/plans/only.md"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan"

if "$ROOT/bin/bdc" plan resolve --root "$tmp" >/tmp/bdc-plan-resolve-empty.out 2>/tmp/bdc-plan-resolve-empty.err; then
  printf 'resolver: expected no approved plan failure\n' >&2
  exit 1
fi

"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE >/dev/null
resolved="$("$ROOT/bin/bdc" plan resolve --root "$tmp" --write-current)"
test "$resolved" = "$plan"
test "$(cat "$tmp/.bdc/state/current-plan")" = "$plan"

printf 'resolver: ok\n'
