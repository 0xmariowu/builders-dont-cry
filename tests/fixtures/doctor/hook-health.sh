#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" hook-health >/tmp/bdc-hook-health.out
grep -q "hook-health-check: ok" /tmp/bdc-hook-health.out

printf 'hook-health: ok\n'
