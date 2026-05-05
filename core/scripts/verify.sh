#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
verify.sh [--root <path>] [--verdict APPROVE|REQUEST_CHANGES] [--evidence <text>] [--risk <text>] [--next <text>] [--deep] [--subreport-dir <path>]
USAGE
}

root="."
verdict="APPROVE"
evidence=()
risks=()
next_action="ship or continue based on verdict"
deep=0
subreport_dir=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$2"; shift 2 ;;
    --verdict) verdict="$2"; shift 2 ;;
    --evidence) evidence+=("$2"); shift 2 ;;
    --risk) risks+=("$2"); shift 2 ;;
    --next) next_action="$2"; shift 2 ;;
    --deep) deep=1; shift ;;
    --subreport-dir) subreport_dir="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'verify: unknown arg: %s\n' "$1" >&2; exit 3 ;;
  esac
done

if [ "$verdict" != "APPROVE" ] && [ "$verdict" != "REQUEST_CHANGES" ]; then
  printf 'verify: --verdict must be APPROVE or REQUEST_CHANGES\n' >&2
  exit 3
fi

python_args=("$root" "$verdict" "$next_action" "$deep" "$subreport_dir")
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
subreport_dir_raw = args[4]
sep = args.index("--")
evidence = args[5:sep] or ["manual verification record"]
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
    required = {
        "verify-code-reviewer": {"APPROVE"},
        "verify-test-engineer": {"SUFFICIENT", "APPROVE"},
        "verify-security-auditor": {"APPROVE"},
    }
    subreports = []
    blockers = []
    if not subreport_dir_raw:
        request_dir = verdict_dir / "review-requests" / path.stem
        request_dir.mkdir(parents=True, exist_ok=True)
        for name in required:
            request_path = request_dir / f"{name}.md"
            request_path.write_text(
                "\n".join([
                    f"# {name} review request",
                    "",
                    f"Verified HEAD: {head}",
                    f"Target root: {target_root}",
                    "",
                    "Read the matching persona contract, review read-only, and return a JSON subreport.",
                    "Do not edit files.",
                    "",
                ]),
                encoding="utf-8",
            )
        record["deep"] = True
        record["deep_status"] = "requires_host_subreports"
        record["review_requests"] = [str(request_dir / f"{name}.md") for name in sorted(required)]
        record["subreports"] = []
        record["verdict"] = "REQUEST_CHANGES"
        risks.append("deep review requested but no host subreports were supplied")
        tmp = path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        os.replace(tmp, path)
        print(path)
        print(f"Verified HEAD: {head}")
        print("Verdict: REQUEST_CHANGES")
        print(f"Deep review requests: {request_dir}")
        sys.exit(2)
    sub_dir = Path(subreport_dir_raw).expanduser().resolve()
    if not sub_dir.is_dir():
        print(f"verify: --subreport-dir is not a directory: {sub_dir}", file=sys.stderr)
        sys.exit(3)
    for name, ok_verdicts in required.items():
        sub_path = sub_dir / f"{name}.json"
        if not sub_path.is_file():
            blockers.append(f"missing subreport: {name}")
            continue
        try:
            sub = json.loads(sub_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            blockers.append(f"invalid JSON subreport {name}: {exc}")
            continue
        if sub.get("agent") != name:
            blockers.append(f"subreport agent mismatch: expected {name}, got {sub.get('agent')}")
        if sub.get("mode") != "read-only":
            blockers.append(f"subreport not read-only: {name}")
        sub_verdict = str(sub.get("verdict", "")).upper()
        if sub_verdict not in ok_verdicts:
            blockers.append(f"{name} verdict {sub_verdict or '<missing>'}")
        if str(sub.get("verified_head", head)) != head:
            blockers.append(f"{name} verified_head mismatch")
        subreports.append(str(sub_path))
    if blockers:
        verdict = "REQUEST_CHANGES"
        risks.extend(blockers)
    record["deep"] = True
    record["deep_status"] = "subreports_merged"
    record["subreports"] = subreports
    record["verdict"] = verdict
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
