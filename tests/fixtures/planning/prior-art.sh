#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" plan prior-art --root "$tmp" --query checkout >/tmp/bdc-prior-art-empty.out
grep -q "not_configured" /tmp/bdc-prior-art-empty.out

mkdir -p "$tmp/.bdc/handoffs"
printf 'checkout flow decision\n' > "$tmp/.bdc/handoffs/checkout.md"
"$ROOT/bin/bdc" plan prior-art --root "$tmp" --query checkout >/tmp/bdc-prior-art-found.out
grep -q "found" /tmp/bdc-prior-art-found.out
grep -q "checkout.md" "$tmp/.bdc/state/prior-art.json"

printf 'prior-art: ok\n'
