#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/events.jsonl" <<'JSONL'
{"schema_version":1,"status":"failed","signature":"same-test"}
{"schema_version":1,"status":"failed","signature":"same-test"}
{"schema_version":1,"status":"passed","signature":"same-test"}
JSONL
"$ROOT/bin/bdc" three-strike --events "$tmp/events.jsonl" >/tmp/bdc-three-ok.out
grep -q "three-strike-detector: ok" /tmp/bdc-three-ok.out

cat >> "$tmp/events.jsonl" <<'JSONL'
{"schema_version":1,"status":"failed","signature":"same-test"}
JSONL
if "$ROOT/bin/bdc" three-strike --events "$tmp/events.jsonl" >/tmp/bdc-three-bad.out 2>/tmp/bdc-three-bad.err; then
  printf 'three-strike: expected third repeated failure to fail\n' >&2
  exit 1
fi
grep -q "stop repeated failure" /tmp/bdc-three-bad.err

printf 'three-strike: ok\n'
