#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_TARGET_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TARGET_ROOT="${1:-$DEFAULT_TARGET_ROOT}"

python3 - "$TARGET_ROOT" <<'PY'
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

target_root = Path(sys.argv[1]).expanduser()
target_root = target_root.resolve()
env = os.environ.copy()
env["GIT_OPTIONAL_LOCKS"] = "0"


def run_git(root: Path, args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(root), *args],
        capture_output=True,
        env=env,
        text=True,
    )


def parse_worktrees(output: str) -> list[dict[str, str | bool]]:
    records: list[dict[str, str | bool]] = []
    current: dict[str, str | bool] = {}

    for line in output.splitlines():
        if not line:
            if current:
                records.append(current)
                current = {}
            continue

        key, _, value = line.partition(" ")
        if key == "worktree":
            current["path"] = value
        elif key == "branch":
            current["branch"] = value.removeprefix("refs/heads/")
        elif key == "detached":
            current["detached"] = True

    if current:
        records.append(current)

    return records


def has_upstream(worktree: Path) -> bool:
    result = run_git(worktree, ["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}"])
    return result.returncode == 0


def has_unpushed_commits(worktree: Path) -> bool:
    if not has_upstream(worktree):
        return False

    result = run_git(worktree, ["log", "@{u}..HEAD", "--oneline"])
    if result.returncode != 0:
        print(result.stderr, end="", file=sys.stderr)
        raise SystemExit(result.returncode)

    return bool(result.stdout.strip())


def ref_exists(ref: str) -> bool:
    return run_git(target_root, ["show-ref", "--verify", "--quiet", ref]).returncode == 0


def branch_merged_or_disposable(branch: str | None) -> bool:
    if not branch:
        return False

    if branch == "main" or branch == "master":
        return True

    if branch.startswith(("feature/", "fix/", "chore/", "docs/", "spike/")):
        return True

    branch_ref = f"refs/heads/{branch}"
    if not ref_exists(branch_ref):
        return False

    for base in ("main", "master"):
        base_ref = f"refs/heads/{base}"
        if ref_exists(base_ref):
            result = run_git(target_root, ["merge-base", "--is-ancestor", branch_ref, base_ref])
            if result.returncode == 0:
                return True

    return False


def is_active_handoff(text: str) -> bool:
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return False

    for line in lines[1:]:
        if line.strip() == "---":
            return False
        stripped = line.strip()
        if stripped.startswith("#"):
            continue
        if re.fullmatch(r"status\s*:\s*['\"]?active['\"]?\s*(?:#.*)?", stripped):
            return True

    return False


def handoff_mentions(text: str, worktree_path: Path, branch: str | None) -> bool:
    path_text = str(worktree_path)
    if path_text in text:
        return True
    return bool(branch and branch in text)


def no_active_handoff(worktree_path: Path, branch: str | None) -> bool:
    handoff_dir = Path.home() / "BDC" / "handoff"
    if not handoff_dir.is_dir():
        return True

    for handoff in handoff_dir.glob("*.md"):
        try:
            text = handoff.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            text = handoff.read_text(encoding="utf-8", errors="replace")

        if is_active_handoff(text) and handoff_mentions(text, worktree_path, branch):
            return False

    return True


result = run_git(target_root, ["worktree", "list", "--porcelain"])
if result.returncode != 0:
    print(result.stderr, end="", file=sys.stderr)
    raise SystemExit(result.returncode)

records = parse_worktrees(result.stdout)
linked_worktrees = records[1:]

if not linked_worktrees:
    print("[worktree-audit] OK: 0 worktree(s), 0 dangerous")
    raise SystemExit(0)

dangerous = 0
for record in linked_worktrees:
    worktree_path = Path(str(record["path"])).resolve()
    branch = record.get("branch")
    branch_name = str(branch) if isinstance(branch, str) else None

    clean_result = run_git(worktree_path, ["status", "--porcelain"])
    if clean_result.returncode != 0:
        print(clean_result.stderr, end="", file=sys.stderr)
        raise SystemExit(clean_result.returncode)

    clean = clean_result.stdout == ""
    unpushed = has_unpushed_commits(worktree_path)
    merged_or_disposable = branch_merged_or_disposable(branch_name)
    handoff_clear = no_active_handoff(worktree_path, branch_name)

    if clean and unpushed and handoff_clear:
        dangerous += 1

    print(
        json.dumps(
            {
                "path": str(worktree_path),
                "branch": branch_name if branch_name is not None else "detached",
                "clean": clean,
                "unpushed": unpushed,
                "merged_or_disposable": merged_or_disposable,
                "no_active_handoff": handoff_clear,
            },
            sort_keys=False,
        )
    )

count = len(linked_worktrees)
if dangerous:
    print(f"[worktree-audit] DANGER: {dangerous} worktree(s) match clean+unpushed+no-handoff combo")
    raise SystemExit(1)

print(f"[worktree-audit] OK: {count} worktree(s), 0 dangerous")
PY
