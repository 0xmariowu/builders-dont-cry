#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

test -f "$ROOT/core/agents/verify-code-reviewer.md"
test -f "$ROOT/core/agents/verify-test-engineer.md"
test -f "$ROOT/core/agents/verify-security-auditor.md"
grep -q "Read-only" "$ROOT/core/agents/verify-code-reviewer.md"
grep -q "Do not edit files" "$ROOT/core/agents/verify-security-auditor.md"
grep -q "Do not print secret values" "$ROOT/core/agents/verify-security-auditor.md"

git -C "$tmp" init >/dev/null
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null

"$ROOT/bin/bdc" verify --root "$tmp" --deep --evidence "deep fixture" >/tmp/bdc-deep-verify.out
grep -q "Verified HEAD:" /tmp/bdc-deep-verify.out
test -d "$tmp/.bdc/evidence/verify/subreports"
find "$tmp/.bdc/evidence/verify/subreports" -name 'verify-code-reviewer.json' | grep -q verify-code-reviewer
find "$tmp/.bdc/evidence/verify/subreports" -name 'verify-test-engineer.json' | grep -q verify-test-engineer
find "$tmp/.bdc/evidence/verify/subreports" -name 'verify-security-auditor.json' | grep -q verify-security-auditor

echo "verify-deep-fanout: ok"
