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

"$ROOT/bin/bdc" project-gate --root "$tmp" > "$tmp/preflight.json"
test -f "$tmp/.bdc/state/project-gate.json"

python3 - "$tmp/preflight.json" <<'PY'
import json
import sys
from pathlib import Path

record = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
assert record["schema_version"] == 1
assert record["head"]
assert record["push_policy"] == "branch-pr"
assert "dirty_count" in record
PY

not_git="$(mktemp -d)"
trap 'rm -rf "$tmp" "$not_git"' EXIT
if "$ROOT/bin/bdc" project-gate --root "$not_git" >/tmp/bdc-preflight-not-git.out 2>/tmp/bdc-preflight-not-git.err; then
  printf 'project-gate-preflight: non-git root should fail\n' >&2
  exit 1
fi

printf 'project-gate-preflight: ok\n'
