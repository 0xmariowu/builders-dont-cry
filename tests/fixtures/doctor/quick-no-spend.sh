#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

"$ROOT/bin/bdc" doctor | grep -q "quick-no-spend"
grep -q "paid model calls" "$ROOT/core/skills/health/SKILL.md"

echo "doctor-quick-no-spend: ok"
