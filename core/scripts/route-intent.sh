#!/usr/bin/env bash
set -euo pipefail

prompt="${*:-}"
if [ -z "$prompt" ] && [ ! -t 0 ]; then
  prompt="$(cat)"
fi

if [ -z "$prompt" ]; then
  printf 'route-intent: usage: route-intent.sh <prompt>\n' >&2
  exit 3
fi

python3 - "$prompt" <<'PY'
import json
import re
import sys
import hashlib

prompt = sys.argv[1]
text = prompt.lower()

EXCLUDED_PHRASES = [
    "cloud sandbox",
    "local vm",
    "visual automation",
    "domain plugin",
    "knowledge graph",
    "media extraction",
    "media-to-text",
    "video-to-text",
    "daily content summary",
    "statusline",
    "usage monitor",
    "cost surface",
    "routing quality benchmark",
    "lesson crystallization",
]
EXCLUDED_HASHES = {
    "7cc94cbe9fff0461b0a3ad824fdf5716f030dd26ba1c7f8ea83783bfaa45d211",
    "51de94a381df0c78e916dfefc70154cbd30c80624bf50cad135acad99865b874",
    "e022672869c58eb4b74a5d1bcb06f17c322933469bb0d055cdcdc41a5a46493f",
    "aaef3928cdb8052e107b1f5fb01b60a1e9461a72fbd484f0df71b8553196d0e9",
    "1a0e2bb496c0f285d9f40beddaca45b99333d0223c5d5f9adfec9d9433e32c64",
    "e3cd3c8cbe5a0cbaf7e15fb52dee15106615b5d5ecf2d2b81de8311a91c37b03",
    "e157958344cd1a6fd26d5c39f4d6a6641b8793b857057a8636c8f77fe5bba991",
    "f003792b8308b5b175a6f9499092a1598d19ee13dcd6ad32727746b8899a5292",
    "e3b648950a93c6b3b3155604dd4baf24ec836b77e0342bb96bf03e289686491d",
    "6c88139dd08804b3e38f987f487d5f213ef9a4953c8c77961c3f953a90c01ae8",
    "abe55b23eb41e50f4777bcbd575d4f5f58498f7ed50825335351d65bf7162d49",
    "dc8727cde19f866317e87250ee704845aa8f43c8a99893f177de0ba065913cc1",
}


def normalized_candidates(value):
    tokens = re.findall(r"[a-z0-9][a-z0-9_.-]*", value)
    candidates = set(tokens)
    for width in range(2, 5):
        for idx in range(0, max(0, len(tokens) - width + 1)):
            candidates.add(" ".join(tokens[idx:idx + width]))
    return candidates


def matches_excluded_route(value):
    if any(phrase in value for phrase in EXCLUDED_PHRASES):
        return True
    for candidate in normalized_candidates(value):
        if hashlib.sha256(candidate.encode("utf-8")).hexdigest() in EXCLUDED_HASHES:
            return True
    return False

discussion = [
    "think", "compare", "judge", "brainstorm", "what do you think",
    "review the idea", "怎么看", "比较", "判断", "想想",
]
routes = [
    ("watch-pr", [r"\bpr\b", "pull request", "ci", "review", "merge"]),
    ("handoff", ["handoff", "交接"]),
    ("pickup", ["pickup", "resume", "继续上次", "接上"]),
    ("ship", ["ship", "release", "publish", "发布"]),
    ("verify", ["verify", "test evidence", "验证", "检查证据"]),
    ("execute", ["execute", "implement", "implementation", "implementing", "fix", "build this", "开始执行", "开发", "修复"]),
    ("plan", ["plan", "计划", "拆解"]),
    ("idea", ["idea", "clarify", "需求", "想法"]),
    ("health", ["doctor", "health", "诊断"]),
]

workflow = "discussion"
confidence = "low"
reason = "ordinary discussion"

if matches_excluded_route(text):
    workflow = "discussion"
    confidence = "medium"
    reason = "excluded workflow stays outside BDC core"
elif any(token in text for token in discussion):
    workflow = "discussion"
    confidence = "medium"
    reason = "discussion intent"
elif re.search(r"^\s*(plan|make a plan|write a plan)\b", text) or text.strip().startswith("计划"):
    workflow = "plan"
    confidence = "medium"
    reason = "matched plan intent"
else:
    for candidate, tokens in routes:
        for token in tokens:
            if token.startswith(r"\b"):
                matched = re.search(token, text)
            elif re.fullmatch(r"[a-z0-9_-]+", token):
                matched = re.search(rf"\b{re.escape(token)}\b", text)
            elif re.fullmatch(r"[a-z0-9_-]+(?: [a-z0-9_-]+)+", token):
                matched = re.search(rf"\b{re.escape(token)}\b", text)
            else:
                matched = token in text
            if matched:
                workflow = candidate
                confidence = "high" if candidate in {"execute", "verify", "ship", "handoff", "pickup", "watch-pr"} else "medium"
                reason = f"matched {candidate} intent"
                break
        if workflow != "discussion":
            break

record = {
    "schema_version": 1,
    "workflow": workflow,
    "confidence": confidence,
    "reason": reason,
    "use_bdc": workflow != "discussion" and confidence in {"medium", "high"},
}
print(json.dumps(record, sort_keys=True))
PY
