#!/usr/bin/env python3
"""pr-webhook-server.py — bounded GitHub webhook receiver.

Role in the v7+webhook hybrid: an *accelerator* that nudges the polling
daemon to refresh a specific PR immediately, so we collapse the worst-case
30s polling latency. The daemon remains the source of truth — a missed
delivery (Mac asleep, network down, server crashed) is still recovered by
the next poll tick. GitHub does NOT auto-retry failed deliveries, so we
must not treat webhook events as the only signal.

Responsibilities (all cheap, all return 2xx within 10s):

  1. Verify the X-Hub-Signature-256 HMAC against PR_WEBHOOK_SECRET.
     Reject (401) on mismatch. Never log the secret.
  2. Dedupe by X-GitHub-Delivery. Repeated deliveries are a no-op.
  3. Filter events down to PR-relevant ones (pull_request,
     pull_request_review, *_review_comment, *_review_thread,
     check_run, workflow_run, push-to-default, issue_comment when
     issue is a PR).
  4. Extract repo + PR number; append a one-line dirty marker to
     ${BDC_HOME:-$HOME/.bdc}/watch-pr-dirty.jsonl.
  5. Optionally call pr-watch-register.sh to make sure the PR is
     enrolled with the daemon.

Explicitly NOT done here:
  - No codex spawn, no PR mutation, no anything that takes >1s.
  - No HTTPS / TLS — this server is meant to sit behind a reverse
    proxy (Tailscale Funnel, cloudflared, nginx) that handles TLS.
    See https://docs.github.com/en/webhooks/using-webhooks/
        delivering-webhooks-to-private-systems
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import os
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Optional

# --- config (env-overridable) ---

HOME = Path(os.environ.get("HOME", "<home>"))
BDC_HOME = Path(os.environ.get("BDC_HOME", str(HOME / ".bdc")))
WEBHOOK_PATH = os.environ.get("PR_WEBHOOK_PATH", "/github/webhook")
DIRTY_FILE = Path(os.environ.get("PR_WATCH_DIRTY_FILE", str(BDC_HOME / "watch-pr-dirty.jsonl")))
SEEN_FILE = Path(os.environ.get("PR_WEBHOOK_SEEN_FILE", str(BDC_HOME / "pr-webhook-deliveries.jsonl")))
REGISTER_SCRIPT = Path(os.environ.get(
    "PR_WATCH_REGISTER_SCRIPT",
    str(BDC_HOME / "scripts" / "pr-watch-register.sh"),
))
SEEN_RETENTION = int(os.environ.get("PR_WEBHOOK_SEEN_RETENTION", "10000"))

# Events we care about. Anything else returns 204 immediately.
ACCEPTED_EVENTS = {
    "pull_request",
    "pull_request_review",
    "pull_request_review_comment",
    "pull_request_review_thread",
    "check_run",
    "check_suite",
    "workflow_run",
    "issue_comment",   # only when issue is a PR
    "push",            # only main / default branch (post-merge CI signal)
    "ping",            # GitHub's "you set this up correctly" probe
}


def verify_signature(secret: bytes, body: bytes, header: Optional[str]) -> bool:
    """Constant-time HMAC SHA-256 verify."""
    if not header or not header.startswith("sha256="):
        return False
    sent = header.split("=", 1)[1]
    digest = hmac.new(secret, body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(sent, digest)


def already_seen(delivery_id: str) -> bool:
    """Linear scan of the seen-file. Tiny (10k×~70B = ~700KB), single
    user, no hot path — keep it dumb. Auto-truncates at SEEN_RETENTION."""
    if not delivery_id:
        return False
    SEEN_FILE.parent.mkdir(parents=True, exist_ok=True)
    if SEEN_FILE.exists():
        with SEEN_FILE.open("r") as f:
            for line in f:
                if delivery_id in line:
                    return True
    with SEEN_FILE.open("a") as f:
        f.write(json.dumps({"id": delivery_id, "ts": int(time.time())}) + "\n")
    # Truncate if grown too large
    if SEEN_FILE.stat().st_size > SEEN_RETENTION * 80:
        keep = SEEN_FILE.read_text().splitlines()[-SEEN_RETENTION:]
        SEEN_FILE.write_text("\n".join(keep) + "\n")
    return False


def extract_pr(event: str, payload: dict) -> Optional[tuple[str, int, str]]:
    """Return (repo_full_name, pr_number, reason) or None to skip."""
    repo = (payload.get("repository") or {}).get("full_name")
    if not repo:
        return None
    action = payload.get("action", "")

    if event == "pull_request":
        pr = (payload.get("pull_request") or {}).get("number")
        return (repo, pr, f"pr:{action}") if pr else None

    if event in ("pull_request_review",
                 "pull_request_review_comment",
                 "pull_request_review_thread"):
        pr = (payload.get("pull_request") or {}).get("number")
        return (repo, pr, f"{event}:{action}") if pr else None

    if event == "issue_comment":
        # Skip non-PR issues
        issue = payload.get("issue") or {}
        if "pull_request" not in issue:
            return None
        return (repo, issue.get("number"), f"issue_comment:{action}") if issue.get("number") else None

    if event in ("check_run", "check_suite"):
        # PRs are listed under the check object
        block = payload.get("check_run") or payload.get("check_suite") or {}
        prs = block.get("pull_requests") or []
        if prs:
            pr = prs[0].get("number")
            return (repo, pr, f"{event}:{action}") if pr else None
        # No PR linked (e.g. push to main directly): mark repo only
        return (repo, 0, f"{event}:no-pr")

    if event == "workflow_run":
        run = payload.get("workflow_run") or {}
        prs = run.get("pull_requests") or []
        if prs:
            pr = prs[0].get("number")
            return (repo, pr, f"workflow_run:{action}") if pr else None
        # main-branch workflow_run — relevant for post-merge phase
        if run.get("head_branch") in ("main", "master"):
            return (repo, 0, "workflow_run:main")
        return None

    if event == "push":
        ref = payload.get("ref", "")
        if ref in ("refs/heads/main", "refs/heads/master"):
            return (repo, 0, "push:main")
        return None

    return None


def write_dirty(repo: str, pr: int, event: str, action: str, delivery: str, reason: str) -> None:
    DIRTY_FILE.parent.mkdir(parents=True, exist_ok=True)
    line = json.dumps({
        "ts": int(time.time()),
        "delivery": delivery,
        "event": event,
        "action": action,
        "repo": repo,
        "pr": pr,
        "reason": reason,
    })
    with DIRTY_FILE.open("a") as f:
        f.write(line + "\n")


def maybe_register(repo: str, pr: int, reason: str) -> None:
    if pr <= 0:
        return
    if not REGISTER_SCRIPT.exists():
        return
    try:
        subprocess.run(
            ["bash", str(REGISTER_SCRIPT), repo, str(pr), f"webhook:{reason}"],
            check=False, timeout=2,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    except subprocess.TimeoutExpired:
        pass


class WebhookHandler(BaseHTTPRequestHandler):
    server_version = "pr-webhook/1.0"

    # Quiet the default access log — we log decisions ourselves
    def log_message(self, format, *args):  # noqa: A002
        pass

    def _reply(self, code: int, body: str = "") -> None:
        payload = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        if payload:
            self.wfile.write(payload)

    def do_POST(self):
        if self.path != WEBHOOK_PATH:
            self._reply(404, '{"error":"not found"}')
            return

        secret = (self.server.secret or b"")  # type: ignore[attr-defined]
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length) if length > 0 else b""

        sig = self.headers.get("X-Hub-Signature-256", "")
        if not verify_signature(secret, body, sig):
            self._reply(401, '{"error":"bad signature"}')
            return

        event = self.headers.get("X-GitHub-Event", "")
        delivery = self.headers.get("X-GitHub-Delivery", "")

        if event not in ACCEPTED_EVENTS:
            self._reply(204)
            return

        if event == "ping":
            self._reply(200, '{"pong":true}')
            return

        if delivery and already_seen(delivery):
            self._reply(204)
            return

        try:
            payload = json.loads(body or b"{}")
        except json.JSONDecodeError:
            self._reply(400, '{"error":"invalid json"}')
            return

        result = extract_pr(event, payload)
        if not result:
            self._reply(204)
            return

        repo, pr, reason = result
        action = payload.get("action", "")
        write_dirty(repo, pr, event, action, delivery, reason)
        maybe_register(repo, pr, reason)
        self._reply(202, '{"queued":true}')


class WebhookServer(HTTPServer):
    """HTTPServer with a `.secret` attribute for signature verification."""
    def __init__(self, addr, handler, secret: bytes):
        super().__init__(addr, handler)
        self.secret = secret


def main():
    ap = argparse.ArgumentParser(description="GitHub webhook receiver for pr-watch automation")
    ap.add_argument("--host", default=os.environ.get("PR_WEBHOOK_HOST", "127.0.0.1"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("PR_WEBHOOK_PORT", "9123")))
    args = ap.parse_args()

    secret = os.environ.get("PR_WEBHOOK_SECRET", "").encode("utf-8")
    if not secret:
        print("error: PR_WEBHOOK_SECRET env var is required", file=sys.stderr)
        sys.exit(2)

    server = WebhookServer((args.host, args.port), WebhookHandler, secret)
    print(f"pr-webhook-server listening on http://{args.host}:{args.port}{WEBHOOK_PATH}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.shutdown()


if __name__ == "__main__":
    main()
