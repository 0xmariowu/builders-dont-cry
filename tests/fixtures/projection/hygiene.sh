#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" projection-hygiene "$ROOT" >/tmp/bdc-projection-hygiene.out
grep -q "host-projection-hygiene: ok" /tmp/bdc-projection-hygiene.out

printf 'projection-hygiene: ok\n'
