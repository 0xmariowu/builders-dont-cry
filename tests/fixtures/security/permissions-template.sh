#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

for file in "$ROOT"/core/templates/permissions/*.json; do
  python3 -m json.tool "$file" >/dev/null
  grep -q '"schema_version": 1' "$file"
  grep -q '"deny"' "$file"
  if grep -Eq 'auth.json|history.jsonl|BEGIN .*PRIVATE KEY' "$file"; then
    printf 'permissions-template: template contains private material: %s\n' "$file" >&2
    exit 1
  fi
done

printf 'permissions-template: ok\n'
