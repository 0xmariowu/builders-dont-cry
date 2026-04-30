#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/good.json" <<'JSON'
{
  "schema_version": 1,
  "agents": [
    {
      "name": "reviewer",
      "role": "review",
      "mode": "read-only",
      "write_scope": []
    },
    {
      "name": "frontend-worker",
      "role": "coding",
      "mode": "write",
      "write_scope": ["src/ui"]
    },
    {
      "name": "backend-worker",
      "role": "coding",
      "mode": "write",
      "write_scope": ["src/api"]
    }
  ]
}
JSON

cat > "$tmp/conflict.json" <<'JSON'
{
  "schema_version": 1,
  "agents": [
    {
      "name": "worker-a",
      "role": "coding",
      "mode": "write",
      "write_scope": ["src"]
    },
    {
      "name": "worker-b",
      "role": "coding",
      "mode": "write",
      "write_scope": ["src"]
    }
  ]
}
JSON

cat > "$tmp/read-only-write-scope.json" <<'JSON'
{
  "schema_version": 1,
  "agents": [
    {
      "name": "reviewer",
      "role": "review",
      "mode": "read-only",
      "write_scope": ["src"]
    }
  ]
}
JSON

"$ROOT/bin/bdc" route agent-guard "$tmp/good.json" >/dev/null

if "$ROOT/bin/bdc" route agent-guard "$tmp/conflict.json" >/dev/null 2>&1; then
  printf 'agent-guard: conflicting write scopes should fail\n' >&2
  exit 1
fi

if "$ROOT/bin/bdc" route agent-guard "$tmp/read-only-write-scope.json" >/dev/null 2>&1; then
  printf 'agent-guard: read-only write scope should fail\n' >&2
  exit 1
fi

printf 'agent-guard: ok\n'
