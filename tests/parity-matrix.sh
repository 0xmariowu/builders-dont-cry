#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
matrix="$ROOT/docs/capability-matrix.md"
no_missing=0
no_partial=0
allow_excluded_from=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --matrix) matrix="$2"; shift 2 ;;
    --no-missing) no_missing=1; shift ;;
    --no-partial) no_partial=1; shift ;;
    --allow-excluded-from) allow_excluded_from="$2"; shift 2 ;;
    *) printf 'parity-matrix: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ ! -f "$matrix" ]; then
  printf 'parity-matrix: missing matrix: %s\n' "$matrix" >&2
  exit 1
fi

if [ -n "$allow_excluded_from" ] && [ ! -f "$allow_excluded_from" ]; then
  printf 'parity-matrix: exclusions file missing: %s\n' "$allow_excluded_from" >&2
  exit 1
fi

python3 - "$ROOT" "$matrix" "$no_missing" "$no_partial" "$allow_excluded_from" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
matrix = Path(sys.argv[2])
no_missing = sys.argv[3] == "1"
no_partial = sys.argv[4] == "1"
allow_excluded_from = sys.argv[5]

required = [
    "capability_id",
    "behavior",
    "public_equivalent",
    "artifact",
    "fixture",
    "host_behavior",
    "privacy_notes",
    "degradation",
    "status",
    "release_blocker",
]
valid_status = {"implemented", "abstracted", "degraded", "missing", "partial", "docs_only", "excluded"}
errors = []
ids = set()
rows = []
header = None

for raw in matrix.read_text(encoding="utf-8").splitlines():
    line = raw.strip()
    if not line.startswith("|"):
        continue
    cells = [cell.strip() for cell in line.strip("|").split("|")]
    if cells and cells[0] == "capability_id":
        header = cells
        missing = [name for name in required if name not in header]
        if missing:
            errors.append(f"missing columns: {', '.join(missing)}")
        continue
    if line.startswith("|---") or header is None:
        continue
    if len(cells) != len(header):
        errors.append(f"malformed row: {line}")
        continue
    row = dict(zip(header, cells))
    rows.append(row)

if header is None:
    errors.append("missing capability matrix header")

for row in rows:
    cid = row.get("capability_id", "")
    status = row.get("status", "")
    release_blocker = row.get("release_blocker", "").lower()
    if not re.match(r"^[a-z0-9_.-]+$", cid):
        errors.append(f"{cid or '<empty>'}: invalid capability_id")
    if cid in ids:
        errors.append(f"{cid}: duplicate capability_id")
    ids.add(cid)
    if status not in valid_status:
        errors.append(f"{cid}: invalid status: {status}")
    if release_blocker not in {"yes", "no"}:
        errors.append(f"{cid}: release_blocker must be yes or no")
    for field in ["behavior", "host_behavior", "privacy_notes", "degradation"]:
        if not row.get(field, "").strip():
            errors.append(f"{cid}: missing {field}")
    if status == "excluded":
        if release_blocker != "no":
            errors.append(f"{cid}: excluded rows must not be release blockers")
        if allow_excluded_from and not Path(allow_excluded_from).exists():
            errors.append(f"{cid}: exclusions file missing")
        continue
    if release_blocker == "yes" and no_missing and status == "missing":
        errors.append(f"{cid}: release-blocking capability is missing")
    if release_blocker == "yes" and no_partial and status in {"partial", "docs_only"}:
        errors.append(f"{cid}: release-blocking capability is {status}")
    if release_blocker == "yes" and status in {"implemented", "abstracted", "degraded"}:
        for field in ["artifact", "fixture"]:
            paths = re.findall(r"`([^`]+)`", row.get(field, ""))
            if not paths:
                errors.append(f"{cid}: {field} has no path")
                continue
            for rel in paths:
                if rel.startswith("http://") or rel.startswith("https://"):
                    continue
                if not (root / rel).exists():
                    errors.append(f"{cid}: {field} missing: {rel}")

if not rows:
    errors.append("no capability rows found")

if errors:
    for error in errors:
        print(f"parity-matrix: {error}", file=sys.stderr)
    sys.exit(1)

implemented = sum(1 for row in rows if row.get("status") in {"implemented", "abstracted", "degraded"})
blocked = sum(1 for row in rows if row.get("release_blocker") == "yes" and row.get("status") in {"missing", "partial", "docs_only"})
print(f"parity-matrix: ok rows={len(rows)} implemented_or_equivalent={implemented} blocked={blocked}")
PY
