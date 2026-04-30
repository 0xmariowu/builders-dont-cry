#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
private-inventory-reconcile.sh <private-inventory.md> <public-capability-matrix.md>
USAGE
}

private_inventory="${1:-}"
public_matrix="${2:-}"

if [ -z "$private_inventory" ] || [ -z "$public_matrix" ]; then
  usage >&2
  exit 3
fi

if [ ! -f "$private_inventory" ]; then
  printf 'private-inventory-reconcile: private inventory missing: %s\n' "$private_inventory" >&2
  exit 1
fi

if [ ! -f "$public_matrix" ]; then
  printf 'private-inventory-reconcile: public matrix missing: %s\n' "$public_matrix" >&2
  exit 1
fi

python3 - "$private_inventory" "$public_matrix" <<'PY'
import re
import sys
from pathlib import Path

private_path = Path(sys.argv[1])
public_path = Path(sys.argv[2])

def parse_table(path):
    rows = []
    header = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line.startswith("|"):
            continue
        cells = [cell.strip() for cell in line.strip("|").split("|")]
        normalized = [re.sub(r"[^a-z0-9]+", "_", cell.lower()).strip("_") for cell in cells]
        if "capability_id" in normalized:
            header = normalized
            continue
        if line.startswith("|---") or header is None:
            continue
        if len(cells) != len(header):
            continue
        rows.append(dict(zip(header, cells)))
    return rows

private_rows = parse_table(private_path)
public_rows = parse_table(public_path)
public_ids = {row.get("capability_id", "") for row in public_rows}
errors = []

if not private_rows:
    errors.append("private inventory has no capability rows")
if not public_rows:
    errors.append("public matrix has no capability rows")

for row in private_rows:
    cid = row.get("capability_id", "")
    if not cid:
        errors.append("private row missing capability_id")
        continue
    coverage = (row.get("coverage") or row.get("status") or "").lower()
    if coverage == "excluded":
        continue
    if cid not in public_ids:
        errors.append(f"{cid}: missing from public matrix")

if errors:
    for error in errors:
        print(f"private-inventory-reconcile: {error}", file=sys.stderr)
    sys.exit(1)

print(f"private-inventory-reconcile: ok private={len(private_rows)} public={len(public_rows)}")
PY
