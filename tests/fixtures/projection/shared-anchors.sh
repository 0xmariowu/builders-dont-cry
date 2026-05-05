#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" projection-hygiene "$ROOT" >/tmp/bdc-shared-anchors.out
grep -q "host-projection-hygiene: ok" /tmp/bdc-shared-anchors.out
"$ROOT/core/scripts/cross-host-rule-check.sh" --host claude >/tmp/bdc-cross-host-claude.out
grep -q "cross-host-rule-check OK: host=claude" /tmp/bdc-cross-host-claude.out
"$ROOT/core/scripts/cross-host-rule-check.sh" --host codex >/tmp/bdc-cross-host-codex.out
grep -q "cross-host-rule-check OK: host=codex" /tmp/bdc-cross-host-codex.out

printf 'shared-anchors: ok\n'
