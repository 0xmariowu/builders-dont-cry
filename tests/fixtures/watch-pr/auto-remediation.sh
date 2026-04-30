#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" watch-pr auto-remediate example/repo 42 --kind ci-fix --dry-run --root "$tmp" >/dev/null
out="$("$ROOT/bin/bdc" watch-pr flush --root "$tmp")"
printf '%s\n' "$out" | grep -q "\\[auto_handling\\].*auto_ci_fix_dry_run"

"$ROOT/bin/bdc" watch-pr auto-remediate example/repo 42 --kind review-resolve --sensitive --root "$tmp" >/dev/null
out="$("$ROOT/bin/bdc" watch-pr flush --root "$tmp")"
printf '%s\n' "$out" | grep -q "\\[human_action_required\\].*auto_resolve_skip_sensitive"

"$ROOT/bin/bdc" watch-pr auto-remediate example/repo 42 --kind ci-fix --root "$tmp" >/dev/null
test -s "$tmp/.bdc/state/pr-watch/remediation/example-repo-42-ci-fix.md"

printf 'watch-pr-auto-remediation: ok\n'
