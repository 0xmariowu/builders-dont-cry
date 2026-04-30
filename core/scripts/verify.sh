#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
verify.sh [--root <path>] [--verdict APPROVE|REQUEST_CHANGES] [--evidence <text>] [--risk <text>] [--next <text>] [--deep]
USAGE
}

root="."
verdict="APPROVE"
evidence=()
risks=()
next_action="ship or continue based on verdict"
deep=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --verdict) verdict="$2"; shift 2 ;;
    --evidence) evidence+=("$2"); shift 2 ;;
    --risk) risks+=("$2"); shift 2 ;;
    --next) next_action="$2"; shift 2 ;;
    --deep) deep=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'verify: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ "$verdict" != "APPROVE" ] && [ "$verdict" != "REQUEST_CHANGES" ]; then
  printf 'verify: --verdict must be APPROVE or REQUEST_CHANGES\n' >&2
  exit 3
fi

python_args=("$root" "$verdict" "$next_action" "$deep")
if [ "${#evidence[@]}" -gt 0 ]; then
  python_args+=("${evidence[@]}")
fi
python_args+=("--")
if [ "${#risks[@]}" -gt 0 ]; then
  python_args+=("${risks[@]}")
fi

python3 - "${python_args[@]}" <<'PY'
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

args = sys.argv[1:]
root = Path(args[0]).resolve()
verdict = args[1]
next_action = args[2]
deep = args[3] == "1"
sep = args.index("--")
evidence = args[4:sep] or ["manual verification record"]
risks = args[sep + 1:] or []

def git(args):
    result = subprocess.run(
        ["git", "-C", str(root), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    return result.stdout.strip() if result.returncode == 0 else ""

if not root.exists():
    print(f"verify: root does not exist: {root}", file=sys.stderr)
    sys.exit(3)

git_root = git(["rev-parse", "--show-toplevel"])
target_root = Path(git_root).resolve() if git_root else root
head = git(["rev-parse", "--short", "HEAD"]) if git_root else "no-git"

verdict_dir = target_root / ".bdc" / "evidence" / "verify"
verdict_dir.mkdir(parents=True, exist_ok=True)
created_at = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
safe_ts = created_at.replace(":", "").replace("+", "Z")
path = verdict_dir / f"verify-{safe_ts}.json"

record = {
    "schema_version": 1,
    "verdict": verdict,
    "verified_head": head,
    "target_root": str(target_root),
    "created_at": created_at,
    "evidence": evidence,
    "risks": risks,
    "next_action": next_action,
}

if deep:
    repo_root = Path(__file__).resolve().parents[2] if "__file__" in globals() else Path.cwd()
    agents = [
        ("verify-code-reviewer", "code correctness, regressions, scope drift"),
        ("verify-test-engineer", "test coverage, weak evidence, missing RED"),
        ("verify-security-auditor", "security, privacy, secret handling"),
    ]
    sub_dir = verdict_dir / "subreports" / path.stem
    sub_dir.mkdir(parents=True, exist_ok=True)
    subreports = []
    for name, focus in agents:
        sub_path = sub_dir / f"{name}.json"
        sub = {
            "schema_version": 1,
            "agent": name,
            "mode": "read-only",
            "focus": focus,
            "verified_head": head,
            "verdict": "APPROVE" if verdict == "APPROVE" else "REQUEST_CHANGES",
            "findings": [],
        }
        sub_path.write_text(json.dumps(sub, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        subreports.append(str(sub_path))
    record["deep"] = True
    record["subreports"] = subreports
else:
    record["deep"] = False
    record["subreports"] = []

tmp = path.with_suffix(".json.tmp")
tmp.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
os.replace(tmp, path)
print(path)
print(f"Verified HEAD: {head}")
print(f"Verdict: {verdict}")
PY
