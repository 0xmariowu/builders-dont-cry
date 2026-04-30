#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

git -C "$tmp" init >/dev/null
git -C "$tmp" config user.email "bdc@example.com"
git -C "$tmp" config user.name "BDC Test"
printf 'fixture\n' > "$tmp/README.md"
git -C "$tmp" add README.md
git -C "$tmp" commit -m "Initial fixture" >/dev/null
mkdir -p "$tmp/.bdc/plans"

plan="$tmp/.bdc/plans/active.md"
sed "s#> Target root: .#> Target root: $tmp#" "$ROOT/tests/fixtures/plans/valid-plan.md" > "$plan"
perl -0pi -e 's#test -f examples/fixture.txt#test -f README.md#' "$plan"
"$ROOT/bin/bdc" plan review --plan "$plan" --verdict APPROVE >/dev/null
"$ROOT/bin/bdc" plan resolve --root "$tmp" --write-current >/dev/null

"$ROOT/bin/bdc" progress --root "$tmp" --json > "$tmp/.bdc/state/progress-before.json"
"$ROOT/bin/bdc" execute --plan "$plan" --step F001.S1 >/dev/null
"$ROOT/bin/bdc" progress --root "$tmp" --json > "$tmp/.bdc/state/progress-after.json"

python3 - "$tmp/.bdc/state/progress-before.json" "$tmp/.bdc/state/progress-after.json" "$plan" <<'PY'
import json
import sys
from pathlib import Path

before = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
after = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
plan = sys.argv[3]

assert before["active_plan"] == plan
assert before["evidence_status"] == "missing"
assert after["active_plan"] == plan
assert after["evidence_status"] == "present"
assert after["latest_evidence"]["exit_code"] == 0
PY

printf 'progress-dashboard: ok\n'
