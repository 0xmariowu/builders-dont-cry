#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$ROOT/bin/bdc" route model --role coding --host codex > "$tmp/codex-coding.json"
"$ROOT/bin/bdc" route model --role review --host claude-code > "$tmp/claude-review.json"
"$ROOT/bin/bdc" route model --role docs --host cursor > "$tmp/cursor-docs.json"

cat > "$tmp/router.yaml" <<'YAML'
codex.coding: codex/high-reasoning
cursor.review: cursor/manual-review
YAML
"$ROOT/bin/bdc" route model --role coding --host codex --config "$tmp/router.yaml" > "$tmp/codex-override.json"

python3 - "$tmp" <<'PY'
import json
import sys
from pathlib import Path

tmp = Path(sys.argv[1])

def read(name):
    return json.loads((tmp / name).read_text(encoding="utf-8"))

assert read("codex-coding.json")["executor"] == "codex/coding"
assert read("claude-review.json")["executor"] == "claude-code/reviewer"
assert read("cursor-docs.json")["executor"] == "cursor/cli-fallback"
override = read("codex-override.json")
assert override["executor"] == "codex/high-reasoning"
assert override["source"] == "config"
PY

if "$ROOT/bin/bdc" route model --role coding --host unknown >/dev/null 2>&1; then
  printf 'model-router: unsupported host should fail\n' >&2
  exit 1
fi

printf 'model-router: ok\n'
