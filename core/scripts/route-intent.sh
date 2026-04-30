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

prompt = sys.argv[1]
text = prompt.lower()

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

if any(token in text for token in discussion):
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
