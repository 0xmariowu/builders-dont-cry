#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat <<'USAGE'
watch-pr.sh register <repo> <pr> [--reason <text>] [--root <path>]
watch-pr.sh daemon [--once] [--interval <sec>] [--max-ticks <n>] [--mock-state <json>] [--auto-remediate] [--dry-run] [--root <path>]
watch-pr.sh ensure-daemon [--interval <sec>] [--mock-state <json>] [--root <path>]
watch-pr.sh stop-daemon [--root <path>]
watch-pr.sh event <repo> <pr> --type <type> --payload <text> [--tag <tag>] [--root <path>]
watch-pr.sh post-merge <repo> <pr> --status pass|fail|timeout|skip [--payload <text>] [--merge-sha <sha>] [--root <path>]
watch-pr.sh auto-remediate <repo> <pr> [--kind ci-fix|review-resolve] [--dry-run] [--sensitive] [--root <path>]
watch-pr.sh flush [--root <path>]
watch-pr.sh status [--root <path>]
watch-pr.sh ignore <repo> <pr> [--root <path>]
watch-pr.sh unignore <repo> <pr> [--root <path>]
USAGE
}

cmd="${1:-}"
shift || true

if [ -z "$cmd" ]; then
  usage >&2
  exit 3
fi

python3 - "$cmd" "$ROOT" "$@" <<'PY'
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

cmd = sys.argv[1]
repo_root = Path(sys.argv[2]).resolve()
args = sys.argv[3:]

def fail(message: str, code: int = 1) -> None:
    print(f"watch-pr: {message}", file=sys.stderr)
    sys.exit(code)

def pop_option(name: str, default: str = "") -> str:
    global args
    if name not in args:
        return default
    idx = args.index(name)
    try:
        value = args[idx + 1]
    except IndexError:
        fail(f"{name} requires a value", 3)
    args = args[:idx] + args[idx + 2:]
    return value

def pop_flag(name: str) -> bool:
    global args
    if name not in args:
        return False
    args = [arg for arg in args if arg != name]
    return True

root_explicit = "--root" in args
root = Path(pop_option("--root", ".")).resolve()
if not root.exists():
    fail(f"root does not exist: {root}", 3)

bdc_home = Path((root / ".bdc") if root_explicit else os.environ.get("BDC_HOME", root / ".bdc")).expanduser().resolve()
state_dir = Path(os.environ.get("PR_WATCH_STATE_DIR") or (bdc_home / "watch-pr-state")).expanduser().resolve()
events_file = Path(os.environ.get("PR_EVENTS_FILE") or (bdc_home / "pr-events.jsonl")).expanduser().resolve()
cursor_file = Path(os.environ.get("PR_EVENTS_CURSOR") or (bdc_home / "pr-events.cursor")).expanduser().resolve()
active_dir = state_dir / "active"
ignored_dir = state_dir / "ignored"
fingerprint_dir = state_dir / "fingerprints"
post_merge_dir = state_dir / "post_merge"
remediation_dir = state_dir / "remediation"
daemon_lock = state_dir / "daemon.pid"

for directory in [
    state_dir,
    events_file.parent,
    active_dir,
    ignored_dir,
    fingerprint_dir,
    post_merge_dir,
    remediation_dir,
]:
    directory.mkdir(parents=True, exist_ok=True)

def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()

def slug(repo: str, pr: str) -> str:
    safe_repo = re.sub(r"[^A-Za-z0-9_.-]+", "-", repo).strip("-")
    return f"{safe_repo}-{pr}"

def parse_pair():
    if len(args) < 2:
        fail(f"{cmd} requires <repo> <pr>", 3)
    repo, pr = args[0], args[1]
    if not re.match(r"^[0-9]+$", pr):
        fail("pr must be numeric", 3)
    return repo, pr

def infer_tag(event_type: str) -> str:
    if event_type in {"registered", "baseline", "watch_skip"}:
        return "watching"
    if event_type in {
        "ci_running",
        "ci_passed",
        "review_pending",
        "review_approved",
        "merge_pending",
        "ready_to_merge",
        "poll_missing",
        "post_merge_pending",
    }:
        return "in_progress"
    if event_type.startswith("auto_"):
        if "skip_sensitive" in event_type or "requires_host" in event_type:
            return "human_action_required"
        return "auto_handling"
    if event_type in {
        "ci_failed",
        "changes_requested",
        "conflict",
        "post_merge_fail",
        "post_merge_timeout",
        "sensitive_path",
        "poll_error",
        "unresolved_threads",
    }:
        return "human_action_required"
    if event_type in {"merged", "closed", "post_merge_pass", "post_merge_skip", "ignored", "unignored"}:
        return "done"
    return "in_progress"

def append_event(repo: str, pr: str, event_type: str, payload: str, tag: str = "") -> None:
    record = {
        "schema_version": 1,
        "repo": repo,
        "pr": int(pr),
        "type": event_type,
        "tag": tag or infer_tag(event_type),
        "payload": payload,
        "ts": utc_now(),
    }
    with events_file.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, sort_keys=True) + "\n")

def active_meta_paths():
    paths = list(active_dir.glob("*.meta")) + list(active_dir.glob("*.json"))
    return sorted(paths)

def remove_active(key: str) -> None:
    for suffix in (".meta", ".json"):
        path = active_dir / f"{key}{suffix}"
        if path.exists():
            path.unlink()

def active_records():
    records = []
    for path in active_meta_paths():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            continue
        repo = str(data.get("repo", ""))
        pr = str(data.get("pr", ""))
        if repo and pr:
            records.append((repo, pr, path, data))
    return records

def load_mock_states(path: str):
    if not path:
        return []
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if isinstance(data, dict) and "prs" in data:
        data = data["prs"]
    if not isinstance(data, list):
        fail("--mock-state must contain a JSON array or {\"prs\": [...]} object", 3)
    return data

def mock_state_for(mock_states, repo: str, pr: str):
    for record in mock_states:
        if str(record.get("repo", "")) == repo and str(record.get("pr", "")) == str(pr):
            return record
    return None

def gh_json(repo: str, pr: str):
    if not shutil.which("gh"):
        return {"error": "gh not found; use --mock-state or install GitHub CLI"}
    result = subprocess.run(
        [
            "gh",
            "pr",
            "view",
            pr,
            "--repo",
            repo,
            "--json",
            "state,mergeable,mergeStateStatus,reviewDecision,statusCheckRollup,latestReviews,mergeCommit,mergedAt,url",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    if result.returncode != 0:
        return {"error": result.stderr.strip() or "gh pr view failed"}
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError:
        return {"error": "gh returned invalid JSON"}

def normalize_state(raw):
    if raw is None:
        return {"error": "not found in mock state"}
    if "error" in raw:
        return {"error": raw["error"]}

    status_rollup = raw.get("statusCheckRollup") or []
    ci = str(raw.get("ci", "")).lower()
    failed_names = []
    running_names = []
    if not ci and isinstance(status_rollup, list):
        for check in status_rollup:
            conclusion = str(check.get("conclusion") or "").lower()
            status = str(check.get("status") or "").lower()
            name = str(check.get("name") or check.get("workflowName") or "check")
            if conclusion in {"failure", "timed_out", "cancelled", "action_required"}:
                failed_names.append(name)
            elif status in {"queued", "in_progress", "pending", "waiting"} or not conclusion:
                running_names.append(name)
        if failed_names:
            ci = "failure"
        elif running_names:
            ci = "running"
        elif status_rollup:
            ci = "success"
        else:
            ci = "unknown"
    ci = ci or "unknown"

    merge_commit = raw.get("mergeCommit") or {}
    return {
        "state": str(raw.get("state", "OPEN")).upper(),
        "ci": ci.upper(),
        "ci_failed_names": raw.get("ci_failed_names") or failed_names,
        "review": str(raw.get("review") or raw.get("reviewDecision") or "none").upper(),
        "merge_state": str(raw.get("merge_state") or raw.get("mergeStateStatus") or raw.get("mergeable") or "unknown").upper(),
        "unresolved": int(raw.get("unresolved", 0) or 0),
        "post_merge": str(raw.get("post_merge", "")).lower(),
        "post_merge_payload": str(raw.get("post_merge_payload", "")),
        "merge_sha": str(raw.get("merge_sha") or merge_commit.get("oid") or ""),
        "merged_at": str(raw.get("mergedAt") or raw.get("merged_at") or ""),
        "url": str(raw.get("url") or ""),
    }

def fingerprint_for(state):
    data = json.dumps(state, sort_keys=True)
    return hashlib.sha1(data.encode("utf-8")).hexdigest()

def seen_before(repo: str, pr: str, state) -> bool:
    path = fingerprint_dir / f"{slug(repo, pr)}.fp"
    fp = fingerprint_for(state)
    old = path.read_text(encoding="utf-8").strip() if path.exists() else ""
    path.write_text(fp + "\n", encoding="utf-8")
    return old == fp

def write_post_merge(repo: str, pr: str, status: str, payload: str, merge_sha: str = ""):
    status_map = {
        "pass": "post_merge_pass",
        "fail": "post_merge_fail",
        "timeout": "post_merge_timeout",
        "skip": "post_merge_skip",
        "pending": "post_merge_pending",
    }
    if status not in status_map:
        fail("--status must be pass, fail, timeout, skip, or pending", 3)
    key = slug(repo, pr)
    report = {
        "schema_version": 1,
        "repo": repo,
        "pr": int(pr),
        "status": status,
        "payload": payload,
        "merge_sha": merge_sha,
        "updated_at": utc_now(),
    }
    (post_merge_dir / f"{key}.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    append_event(repo, pr, status_map[status], payload or status)
    if status in {"pass", "fail", "timeout", "skip"}:
        remove_active(key)

def check_post_merge_live(repo: str, pr: str, merge_sha: str) -> bool:
    if not merge_sha or not shutil.which("gh"):
        return False
    result = subprocess.run(
        [
            "gh",
            "run",
            "list",
            "--repo",
            repo,
            "--branch",
            "main",
            "--commit",
            merge_sha,
            "--json",
            "conclusion,status,name",
            "--limit",
            "20",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    if result.returncode != 0:
        return False
    try:
        runs = json.loads(result.stdout)
    except json.JSONDecodeError:
        return False
    if not runs:
        return False
    failures = [
        str(run.get("name") or "run")
        for run in runs
        if str(run.get("conclusion") or "").upper() in {"FAILURE", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED"}
    ]
    if failures:
        write_post_merge(repo, pr, "fail", "main CI failed: " + " / ".join(failures), merge_sha)
        return True
    pending = [
        run
        for run in runs
        if str(run.get("status") or "").upper() not in {"COMPLETED"}
        or not str(run.get("conclusion") or "")
    ]
    if pending:
        return False
    write_post_merge(repo, pr, "pass", f"main CI all passed ({len(runs)} run(s))", merge_sha)
    return True

def maybe_auto_remediate(repo: str, pr: str, kind: str, dry_run: bool, sensitive: bool, reason: str) -> None:
    event_prefix = "auto_ci_fix" if kind == "ci-fix" else "auto_resolve"
    if sensitive:
        append_event(repo, pr, f"{event_prefix}_skip_sensitive", f"sensitive path or workflow: {reason}")
        return
    if dry_run:
        append_event(repo, pr, f"{event_prefix}_dry_run", f"would start {kind}: {reason}")
        return
    key = slug(repo, pr)
    plan_path = remediation_dir / f"{key}-{kind}.md"
    plan_path.write_text(
        "\n".join([
            f"# PR remediation: {repo}#{pr}",
            "",
            f"kind: {kind}",
            f"reason: {reason}",
            "",
            "## Contract",
            "",
            "- Reproduce the failure before editing.",
            "- Keep the fix scoped to the PR.",
            "- Run verification before reporting completion.",
            "- Do not push unless the builder explicitly allows it.",
            "",
        ]) + "\n",
        encoding="utf-8",
    )
    append_event(repo, pr, f"{event_prefix}_requires_host", f"host agent remediation plan: {plan_path}")

def process_state(repo: str, pr: str, raw, auto: bool, dry_run: bool) -> None:
    state = normalize_state(raw)
    if "error" in state:
        append_event(repo, pr, "poll_error", state["error"])
        return
    key = slug(repo, pr)
    pending_post_merge = post_merge_dir / f"{key}.json"
    if state["state"] == "MERGED" and pending_post_merge.exists() and not state["post_merge"]:
        try:
            pending = json.loads(pending_post_merge.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            pending = {}
        if pending.get("status") == "pending" and check_post_merge_live(repo, pr, str(pending.get("merge_sha") or state["merge_sha"])):
            return
    if seen_before(repo, pr, state):
        return

    if state["state"] == "MERGED":
        append_event(repo, pr, "merged", state["merged_at"] or "merged")
        if state["post_merge"]:
            write_post_merge(
                repo,
                pr,
                state["post_merge"],
                state["post_merge_payload"] or f"post-merge {state['post_merge']}",
                state["merge_sha"],
            )
        elif state["merge_sha"]:
            write_post_merge(repo, pr, "pending", "merged; waiting for main branch verification", state["merge_sha"])
        return
    if state["state"] == "CLOSED":
        append_event(repo, pr, "closed", "closed without merge")
        remove_active(key)
        return

    ci = state["ci"]
    review = state["review"]
    merge_state = state["merge_state"]
    unresolved = state["unresolved"]

    if ci in {"FAILURE", "FAILED", "ERROR", "TIMED_OUT", "CANCELLED"}:
        names = state["ci_failed_names"]
        payload = "CI failed" + (": " + " / ".join(map(str, names)) if names else "")
        append_event(repo, pr, "ci_failed", payload)
        if auto:
            maybe_auto_remediate(repo, pr, "ci-fix", dry_run, False, payload)
        return
    if review == "CHANGES_REQUESTED":
        append_event(repo, pr, "changes_requested", "review requested changes")
        return
    if unresolved > 0:
        payload = f"{unresolved} unresolved review thread(s)"
        append_event(repo, pr, "unresolved_threads", payload)
        if auto:
            maybe_auto_remediate(repo, pr, "review-resolve", dry_run, False, payload)
        return
    if merge_state in {"DIRTY", "CONFLICTING", "CONFLICT"}:
        append_event(repo, pr, "conflict", f"merge state {merge_state}")
        return
    if ci in {"RUNNING", "PENDING", "QUEUED", "IN_PROGRESS", "UNKNOWN"}:
        append_event(repo, pr, "ci_running", f"CI {ci.lower()}")
        return
    if review in {"REVIEW_REQUIRED", "PENDING"}:
        append_event(repo, pr, "review_pending", review.lower())
        return
    if merge_state in {"BLOCKED", "BEHIND", "HAS_HOOKS", "UNSTABLE", "UNKNOWN", "DRAFT"}:
        append_event(repo, pr, "merge_pending", f"merge state {merge_state}")
        return
    if review == "APPROVED":
        append_event(repo, pr, "review_approved", "review approved")
    append_event(repo, pr, "ready_to_merge", "PR appears ready; builder decides whether to merge")

def run_daemon(once: bool, interval: int, max_ticks: int, mock_path: str, auto: bool, dry_run: bool) -> None:
    ticks = 0
    while True:
        mock_states = load_mock_states(mock_path)
        records = active_records()
        if not records:
            print("watch-pr: no active PRs")
        for repo, pr, _path, _data in records:
            if (ignored_dir / f"{slug(repo, pr)}.json").exists():
                append_event(repo, pr, "watch_skip", "ignored PR")
                continue
            raw = mock_state_for(mock_states, repo, pr) if mock_path else gh_json(repo, pr)
            process_state(repo, pr, raw, auto, dry_run)
        ticks += 1
        if once or (max_ticks and ticks >= max_ticks):
            break
        time.sleep(interval)
    print(f"watch-pr: daemon tick(s)={ticks}")

if cmd == "register":
    repo, pr = parse_pair()
    reason = pop_option("--reason", "manual")
    key = slug(repo, pr)
    if (ignored_dir / f"{key}.json").exists():
        append_event(repo, pr, "watch_skip", "ignored PR not registered", "done")
        print(f"watch-pr: ignored {repo}#{pr}")
        sys.exit(0)
    meta = {
        "schema_version": 1,
        "repo": repo,
        "pr": int(pr),
        "reason": reason,
        "registered_at": utc_now(),
    }
    (active_dir / f"{key}.meta").write_text(json.dumps(meta, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    append_event(repo, pr, "registered", f"registered for watch: {reason}", "watching")
    print(f"watch-pr: registered {repo}#{pr}")
elif cmd == "daemon":
    once = pop_flag("--once")
    auto = pop_flag("--auto-remediate")
    dry_run = pop_flag("--dry-run")
    interval = int(pop_option("--interval", "30"))
    max_ticks = int(pop_option("--max-ticks", "1" if once else "0"))
    mock_path = pop_option("--mock-state")
    if interval < 1:
        fail("--interval must be >= 1", 3)
    if max_ticks < 0:
        fail("--max-ticks must be >= 0", 3)
    if daemon_lock.exists() and not once:
        old_pid = daemon_lock.read_text(encoding="utf-8").strip()
        if old_pid:
            try:
                os.kill(int(old_pid), 0)
                fail(f"daemon already running pid={old_pid}", 2)
            except PermissionError:
                fail(f"daemon lock exists but pid is not inspectable: {old_pid}", 2)
            except (ValueError, ProcessLookupError):
                daemon_lock.unlink(missing_ok=True)
    if not once:
        daemon_lock.write_text(str(os.getpid()) + "\n", encoding="utf-8")
    try:
        run_daemon(once, interval, max_ticks, mock_path, auto, dry_run)
    finally:
        if not once and daemon_lock.exists() and daemon_lock.read_text(encoding="utf-8").strip() == str(os.getpid()):
            daemon_lock.unlink()
elif cmd == "ensure-daemon":
    interval = pop_option("--interval", "30")
    mock_path = pop_option("--mock-state")
    if daemon_lock.exists():
        old_pid = daemon_lock.read_text(encoding="utf-8").strip()
        try:
            os.kill(int(old_pid), 0)
            print(f"watch-pr: daemon already running pid={old_pid}")
            sys.exit(0)
        except PermissionError:
            fail(f"daemon lock exists but pid is not inspectable: {old_pid}", 2)
        except (ValueError, ProcessLookupError):
            daemon_lock.unlink(missing_ok=True)
    command = [
        str(repo_root / "bin/bdc"),
        "watch-pr",
        "daemon",
        "--root",
        str(root),
        "--interval",
        interval,
    ]
    if mock_path:
        command += ["--mock-state", mock_path]
    log_path = state_dir / "daemon.log"
    log = log_path.open("ab")
    proc = subprocess.Popen(command, stdout=log, stderr=log, start_new_session=True)
    for _ in range(20):
        if daemon_lock.exists():
            break
        time.sleep(0.05)
    if not daemon_lock.exists():
        daemon_lock.write_text(str(proc.pid) + "\n", encoding="utf-8")
    print(f"watch-pr: daemon started pid={proc.pid} log={log_path}")
elif cmd == "stop-daemon":
    if not daemon_lock.exists():
        print("watch-pr: daemon not running")
        sys.exit(0)
    pid_raw = daemon_lock.read_text(encoding="utf-8").strip()
    try:
        os.kill(int(pid_raw), signal.SIGTERM)
    except (ValueError, ProcessLookupError):
        pass
    daemon_lock.unlink(missing_ok=True)
    print("watch-pr: daemon stopped")
elif cmd == "event":
    repo, pr = parse_pair()
    event_type = pop_option("--type")
    payload = pop_option("--payload")
    tag = pop_option("--tag")
    if not event_type or not payload:
        fail("event requires --type and --payload", 3)
    if tag and tag not in {"watching", "in_progress", "auto_handling", "human_action_required", "done"}:
        fail(f"invalid tag: {tag}", 3)
    append_event(repo, pr, event_type, payload, tag)
    print(f"watch-pr: event {event_type} for {repo}#{pr}")
elif cmd == "post-merge":
    repo, pr = parse_pair()
    status = pop_option("--status")
    payload = pop_option("--payload", status)
    merge_sha = pop_option("--merge-sha")
    write_post_merge(repo, pr, status, payload, merge_sha)
    print(f"watch-pr: post-merge {status} for {repo}#{pr}")
elif cmd == "auto-remediate":
    repo, pr = parse_pair()
    kind = pop_option("--kind", "ci-fix")
    dry_run = pop_flag("--dry-run")
    sensitive = pop_flag("--sensitive")
    if kind not in {"ci-fix", "review-resolve"}:
        fail("--kind must be ci-fix or review-resolve", 3)
    maybe_auto_remediate(repo, pr, kind, dry_run, sensitive, "manual trigger")
    print(f"watch-pr: auto-remediate {kind} for {repo}#{pr}")
elif cmd == "ignore":
    repo, pr = parse_pair()
    key = slug(repo, pr)
    (ignored_dir / f"{key}.json").write_text(json.dumps({"repo": repo, "pr": int(pr)}, sort_keys=True) + "\n", encoding="utf-8")
    remove_active(key)
    append_event(repo, pr, "ignored", "watch ignored", "done")
    print(f"watch-pr: ignored {repo}#{pr}")
elif cmd == "unignore":
    repo, pr = parse_pair()
    key = slug(repo, pr)
    ignored = ignored_dir / f"{key}.json"
    if ignored.exists():
        ignored.unlink()
    append_event(repo, pr, "unignored", "watch unignored", "done")
    print(f"watch-pr: unignored {repo}#{pr}")
elif cmd == "status":
    active = active_meta_paths()
    ignored = sorted(ignored_dir.glob("*.json"))
    post_merge = sorted(post_merge_dir.glob("*.json"))
    daemon = "stopped"
    if daemon_lock.exists():
        daemon = f"pid={daemon_lock.read_text(encoding='utf-8').strip()}"
    print(f"PR watch active={len(active)} ignored={len(ignored)} post_merge={len(post_merge)} daemon={daemon}")
    for path in active:
        data = json.loads(path.read_text(encoding="utf-8"))
        print(f"- {data['repo']}#{data['pr']} [watching]")
elif cmd == "flush":
    if not events_file.exists():
        print("PR watch: no events")
        sys.exit(0)
    cursor = 0
    if cursor_file.exists():
        try:
            cursor = int(cursor_file.read_text(encoding="utf-8").strip() or "0")
        except ValueError:
            cursor = 0
    data = events_file.read_bytes()
    unread = data[cursor:]
    cursor_file.write_text(str(len(data)), encoding="utf-8")
    lines = [line for line in unread.decode("utf-8").splitlines() if line.strip()]
    if not lines:
        print("PR watch: no new events")
        sys.exit(0)
    records = [json.loads(line) for line in lines]
    print(f"PR watch updates: {len(records)} event(s)")
    print("Only [human_action_required] rows need builder action.")
    for record in records[-20:]:
        print(f"- [{record['tag']}] {record['repo']}#{record['pr']} {record['type']}: {record['payload']}")
else:
    fail(f"unknown command: {cmd}", 3)
PY
