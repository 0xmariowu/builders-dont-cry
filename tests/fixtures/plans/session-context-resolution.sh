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
mkdir -p "$tmp/.bdc/plans" "$tmp/.bdc/state"

plan_a="$tmp/.bdc/plans/a.md"
plan_b="$tmp/.bdc/plans/b.md"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan_a"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan_b"
printf '\nSession specific plan.\n' >> "$plan_b"

"$ROOT/bin/bdc" plan review --plan "$plan_a" --verdict APPROVE >/dev/null
"$ROOT/bin/bdc" plan review --plan "$plan_b" --verdict APPROVE >/dev/null

if "$ROOT/bin/bdc" plan resolve --root "$tmp" >/tmp/bdc-plan-resolve-many.out 2>/tmp/bdc-plan-resolve-many.err; then
  printf 'session-context-resolution: expected multiple-plan failure\n' >&2
  exit 1
fi

resolved="$("$ROOT/bin/bdc" plan resolve --root "$tmp" --session-plan "$plan_b")"
test "$resolved" = "$plan_b"

printf '%s\n' "$plan_a" > "$tmp/.bdc/state/session-plan"
resolved="$("$ROOT/bin/bdc" plan resolve --root "$tmp")"
test "$resolved" = "$plan_a"

printf 'session-context-resolution: ok\n'
