#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
plan-review.sh review --plan <plan> [--verdict APPROVE|REQUEST_CHANGES] [--summary <text>]
plan-review.sh check --plan <plan>
plan-review.sh hash --plan <plan>
USAGE
}

cmd="${1:-}"
shift || true

if [ -z "$cmd" ]; then
  usage >&2
  exit 3
fi

plan=""
verdict="APPROVE"
summary="plan reviewed"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --plan) plan="$2"; shift 2 ;;
    --verdict) verdict="$2"; shift 2 ;;
    --summary) summary="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'plan-review: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ -z "$plan" ] || [ ! -f "$plan" ]; then
  printf 'plan-review: --plan must point to an existing plan\n' >&2
  exit 3
fi

if [ "$verdict" != "APPROVE" ] && [ "$verdict" != "REQUEST_CHANGES" ]; then
  printf 'plan-review: --verdict must be APPROVE or REQUEST_CHANGES\n' >&2
  exit 3
fi

python3 - "$cmd" "$plan" "$verdict" "$summary" <<'PY'
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

cmd, plan_arg, verdict, summary = sys.argv[1:5]
plan = Path(plan_arg).resolve()
text = plan.read_text(encoding="utf-8")

def fail(message: str, code: int = 1) -> None:
    print(f"plan-review: {message}", file=sys.stderr)
    sys.exit(code)

def normalized_plan_hash(raw: str) -> str:
    normalized = re.sub(r"^- \[[ xX]\](\s+(?:F\d{3}\.)?S\d+\b)", r"- [ ]\1", raw, flags=re.M)
    return hashlib.sha256(normalized.encode("utf-8")).hexdigest()

def target_root() -> Path:
    match = re.search(r"^> Target root:\s*(.+?)\s*$", text, re.M)
    if not match:
        match = re.search(r"^target_root:\s*(.+?)\s*$", text, re.M)
    if not match:
        fail("plan missing target root", 1)
    root = Path(match.group(1).strip())
    if not root.is_absolute():
        root = (plan.parent / root).resolve()
    return root

def git_head(root: Path) -> str:
    result = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "--short", "HEAD"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else "no-git"

plan_hash = normalized_plan_hash(text)
root = target_root()
review_dir = root / ".bdc" / "state" / "plan-reviews"
review_path = review_dir / f"{plan_hash}.json"

if cmd == "hash":
    print(plan_hash)
    sys.exit(0)

if not root.exists():
    fail(f"target_root does not exist: {root}", 1)

if cmd == "review":
    review_dir.mkdir(parents=True, exist_ok=True)
    record = {
        "schema_version": 1,
        "plan_file": str(plan),
        "plan_hash": plan_hash,
        "target_root": str(root),
        "verdict": verdict,
        "summary": summary,
        "reviewed_head": git_head(root),
        "created_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
    }
    tmp = review_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    os.replace(tmp, review_path)
    print(review_path)
    print(f"Plan hash: {plan_hash}")
    print(f"Verdict: {verdict}")
elif cmd == "check":
    if not review_path.exists():
        fail(f"no review for plan hash: {plan_hash}", 2)
    try:
        record = json.loads(review_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        fail(f"review record is invalid JSON: {review_path}", 2)
    if record.get("verdict") != "APPROVE":
        fail(f"review verdict is {record.get('verdict')}", 2)
    print(f"plan-review: approved {plan_hash}")
else:
    fail(f"unknown command: {cmd}", 3)
PY
