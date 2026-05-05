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
cat > "$plan" <<'PLAN'
schema_version: 1
plan_type: atomic-plan-core-v1
target_root: .
tags: security, migration

## Goal

Verify tag obligations.
PLAN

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

verify_deep="$("$ROOT/bin/bdc" verify --root "$tmp" --deep --subreport-dir "$subreports" | sed -n '1p')"
"$ROOT/bin/bdc" verify-tags --plan "$plan" --verify "$verify_deep" >/tmp/bdc-verify-tags-ok.out
grep -q "verify-tag-obligations: ok" /tmp/bdc-verify-tags-ok.out

verify_shallow="$("$ROOT/bin/bdc" verify --root "$tmp" | sed -n '1p')"
if "$ROOT/bin/bdc" verify-tags --plan "$plan" --verify "$verify_shallow" >/tmp/bdc-verify-tags-bad.out 2>/tmp/bdc-verify-tags-bad.err; then
  printf 'tag-obligations: expected shallow verify to fail security/migration obligations\n' >&2
  exit 1
fi
grep -q "security requires security-auditor" /tmp/bdc-verify-tags-bad.err

printf 'tag-obligations: ok\n'
