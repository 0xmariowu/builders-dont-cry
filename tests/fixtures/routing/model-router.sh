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

codex_coding = read("codex-coding.json")
assert codex_coding["executor"] == "codex exec -m gpt-5.5 -c model_reasoning_effort=xhigh"
assert codex_coding["model"] == "gpt-5.5"
assert codex_coding["family"] == "openai-codex"
assert codex_coding["display_model"] == "Codex GPT-5.5"
claude_review = read("claude-review.json")
assert claude_review["executor"] == "current-claude-code-session-or-review-agent"
assert claude_review["model"] == "opus-4.7"
assert read("cursor-docs.json")["executor"] == "cursor-cli-fallback"
override = read("codex-override.json")
assert override["executor"] == "codex/high-reasoning"
assert override["source"] == "config"
PY

if "$ROOT/bin/bdc" route model --role coding --host unknown >/dev/null 2>&1; then
  printf 'model-router: unsupported host should fail\n' >&2
  exit 1
fi

printf 'model-router: ok\n'
