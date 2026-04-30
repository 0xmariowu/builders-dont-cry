#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap '"$ROOT/bin/bdc" pr-watch-service stop --root "$tmp" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" pr-watch-service status --root "$tmp" | grep -q "daemon=stopped"
"$ROOT/bin/bdc" pr-watch-service start --root "$tmp" --interval 1 >/tmp/bdc-pr-service-start.out
grep -q "daemon started" /tmp/bdc-pr-service-start.out
"$ROOT/bin/bdc" pr-watch-service status --root "$tmp" | grep -q "daemon=pid="
"$ROOT/bin/bdc" pr-watch-service start --root "$tmp" --interval 1 >/tmp/bdc-pr-service-start2.out
grep -q "daemon already running" /tmp/bdc-pr-service-start2.out
"$ROOT/bin/bdc" pr-watch-service stop --root "$tmp" >/tmp/bdc-pr-service-stop.out
grep -q "daemon stopped" /tmp/bdc-pr-service-stop.out

printf 'pr-daemon-supervision: ok\n'
