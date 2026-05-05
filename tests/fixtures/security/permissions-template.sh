#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

for file in "$ROOT"/core/templates/permissions/*.json; do
  python3 -m json.tool "$file" >/dev/null
  grep -q '"schema_version": 1' "$file"
  grep -Eq '"settings_fragment"|"AGENTS_fragment"|"cursor_rules_fragment"' "$file"
  grep -q '.env' "$file"
  grep -q 'secret' "$file"
  if grep -Eq 'auth.json|history.jsonl|BEGIN .*PRIVATE KEY' "$file"; then
    printf 'permissions-template: template contains private material: %s\n' "$file" >&2
    exit 1
  fi
done

python3 - "$ROOT/core/templates/permissions/claude-code.json" <<'PY'
import json
import sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
deny = data["settings_fragment"]["permissions"]["deny"]
for item in ["Read(**/.env)", "Read(**/.env.*)", "Read(~/.config/*secret*)", "Read(**/*.pem)", "Edit(**/.env)"]:
    assert item in deny, item
PY

printf 'permissions-template: ok\n'
