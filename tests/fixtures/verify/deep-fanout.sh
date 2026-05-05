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

subreports="$tmp/subreports"
mkdir -p "$subreports"
head="$(git -C "$tmp" rev-parse --short HEAD)"
cat > "$subreports/verify-code-reviewer.json" <<JSON
{"schema_version":1,"agent":"verify-code-reviewer","mode":"read-only","verified_head":"$head","verdict":"APPROVE","findings":[]}
JSON
cat > "$subreports/verify-test-engineer.json" <<JSON
{"schema_version":1,"agent":"verify-test-engineer","mode":"read-only","verified_head":"$head","verdict":"SUFFICIENT","findings":[]}
JSON
cat > "$subreports/verify-security-auditor.json" <<JSON
{"schema_version":1,"agent":"verify-security-auditor","mode":"read-only","verified_head":"$head","verdict":"APPROVE","findings":[]}
JSON

"$ROOT/bin/bdc" verify --root "$tmp" --deep --subreport-dir "$subreports" --evidence "deep fixture" >/tmp/bdc-deep-verify.out
grep -q "Verified HEAD:" /tmp/bdc-deep-verify.out
record="$(head -1 /tmp/bdc-deep-verify.out)"
grep -q '"deep_status": "subreports_merged"' "$record"
grep -q 'verify-code-reviewer.json' "$record"

if "$ROOT/bin/bdc" verify --root "$tmp" --deep --evidence "missing subreports" >/tmp/bdc-deep-missing.out 2>/tmp/bdc-deep-missing.err; then
  printf 'verify-deep-fanout: expected missing subreports to fail\n' >&2
  exit 1
fi
grep -q "Deep review requests:" /tmp/bdc-deep-missing.out

echo "verify-deep-fanout: ok"
