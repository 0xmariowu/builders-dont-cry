#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/good.md" <<'MD'
# Handoff

## Context

Public fixture.
MD

cat > "$tmp/good.json" <<'JSON'
{"schema_version":1,"kind":"fixture"}
JSON

cat > "$tmp/good.jsonl" <<'JSONL'
{"schema_version":1,"kind":"fixture"}
JSONL

cat > "$tmp/good.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
printf 'ok\n'
SH

"$ROOT/bin/bdc" artifact-check --path "$tmp/good.md" --path "$tmp/good.json" --path "$tmp/good.jsonl" --path "$tmp/good.sh" >/tmp/bdc-artifact-good.out
grep -q "artifact-contract-check: ok" /tmp/bdc-artifact-good.out

printf 'private /%s/%s path\n' Users example > "$tmp/bad.md"
if "$ROOT/bin/bdc" artifact-check --path "$tmp/bad.md" >/tmp/bdc-artifact-bad.out 2>/tmp/bdc-artifact-bad.err; then
  printf 'artifact-contract: expected bad artifact to fail\n' >&2
  exit 1
fi
grep -q "private naming or paths" /tmp/bdc-artifact-bad.err

printf 'artifact-contract: ok\n'
