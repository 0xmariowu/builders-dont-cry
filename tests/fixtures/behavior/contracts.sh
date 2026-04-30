#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

python3 - "$ROOT" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])

def run(*args):
    result = subprocess.run(args, cwd=root, text=True, capture_output=True, check=True)
    return result.stdout

execute = json.loads(run(str(root / "bin/bdc"), "route", "intent", "start implementation"))
discussion = json.loads(run(str(root / "bin/bdc"), "route", "intent", "relationship advice"))

assert execute["workflow"] == "execute"
assert execute["use_bdc"] is True
assert discussion["workflow"] == "discussion"
assert discussion["use_bdc"] is False
PY

printf 'behavior-contracts: ok\n'
