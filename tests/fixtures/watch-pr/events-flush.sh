#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" watch-pr register example/repo 42 --root "$tmp" >/dev/null
"$ROOT/bin/bdc" watch-pr event example/repo 42 --type ci_running --payload "CI is running" --root "$tmp" >/dev/null
"$ROOT/bin/bdc" watch-pr event example/repo 42 --type ci_failed --payload "lint failed" --root "$tmp" >/dev/null

out="$("$ROOT/bin/bdc" watch-pr flush --root "$tmp")"
printf '%s\n' "$out" | grep -q "Only \\[human_action_required\\]"
printf '%s\n' "$out" | grep -q "\\[watching\\]"
printf '%s\n' "$out" | grep -q "\\[in_progress\\]"
printf '%s\n' "$out" | grep -q "\\[human_action_required\\]"

"$ROOT/bin/bdc" watch-pr flush --root "$tmp" | grep -q "no new events"

"$ROOT/bin/bdc" watch-pr ignore example/repo 42 --root "$tmp" >/dev/null
"$ROOT/bin/bdc" watch-pr status --root "$tmp" | grep -q "ignored=1"
"$ROOT/bin/bdc" watch-pr unignore example/repo 42 --root "$tmp" >/dev/null

echo "watch-pr-events-flush: ok"
