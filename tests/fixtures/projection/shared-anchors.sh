#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" projection-hygiene "$ROOT" >/tmp/bdc-shared-anchors.out
grep -q "host-projection-hygiene: ok" /tmp/bdc-shared-anchors.out

printf 'shared-anchors: ok\n'
