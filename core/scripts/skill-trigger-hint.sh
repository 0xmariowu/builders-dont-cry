#!/usr/bin/env bash
# UserPromptSubmit hook — state-based reminder for /execute.
# (legacy name retired 2026-04-26; the skill is now /execute.)
#
# Why this hook exists:
#   T2 eval (Haiku 4.5, 0/3) and baseline eval (Opus 4.7, 0/3) on 2026-04-25 both
#   showed skill description alone is a soft suggestion that the model bypasses
#   in favor of CLAUDE.md's internalized Planning Discipline. The hook is a
#   system-message-priority reminder that the model is much less likely to ignore.
#
# Why /plan is NOT here (decision 2026-04-25):
#   /plan triggering is pure intent — "the user wants to make a plan" vs
#   "the user discusses making a plan". Regex cannot disambiguate. One session
#   produced 4 false positives (meta-discussion, doc quoting, skill-positioning
#   Q&A, conversational "做吧"). builder invokes /plan manually via slash command
#   when a real plan is wanted — slash dispatch is 100% deterministic, hook is not.
#
# Why /execute stays:
#   Two AND conditions, both mechanical:
#     (a) execution-intent keyword in prompt — controls trigger frequency
#     (b) at least one ACTIVE plan (mtime <7d) contains an unfinished `- [ ]` step
#   (b) is the real fix for the 2026-04-25 bug: 70+ archived plans accumulated in
#   plans/, so the old "ls plans/*.md" check was always true. mtime filter +
#   unfinished-step grep narrows to plans actually being worked on.
#
# Input  : Claude Code passes JSON on stdin per hook spec (fields incl. `prompt`).
#          For shell smoke tests, falls back to raw stdin if JSON parse fails.
# Output : injected system message text on stdout (empty = no injection)
# Errors : silent — never block the user prompt; always exit 0.

# No `set -e` and no ERR trap — jq failure on non-JSON input must NOT abort.

if [ "$#" -gt 0 ]; then
  prompt="$*"
  workflow="discussion"
  skills_json="[]"
  if printf '%s' "$prompt" | grep -qiE "开始做|做吧|^go$|^start$|执行|跑起来|走起|implement|approved plan"; then
    workflow="execute"
    skills_json='["execute","verify"]'
  elif printf '%s' "$prompt" | grep -qiE "plan|计划"; then
    workflow="plan"
    skills_json='["plan","verify"]'
  elif printf '%s' "$prompt" | grep -qiE "ship|publish|release|发布"; then
    workflow="ship"
    skills_json='["ship","verify"]'
  fi
  jq -nc --arg workflow "$workflow" --argjson skills "$skills_json" \
    '{workflow:$workflow, skills:$skills}'
  exit 0
fi

input=$(cat 2>/dev/null || true)

# Try to parse Claude Code's JSON envelope; fall back to raw input.
prompt=""
if printf '%s' "$input" | head -c 1 | grep -qE '^\{'; then
  prompt=$(printf '%s' "$input" | jq -r '.prompt // empty' 2>/dev/null) || prompt=""
fi
[ -z "$prompt" ] && prompt="$input"

# Meta-discussion exclude — preserved as a defensive layer (cheap, no harm).
# Talking *about* the BDC should never fire any hook, even if execution
# keywords slip in.
if printf '%s' "$prompt" | grep -qiE "hook|skill-trigger|skill 触发|误触发|regex|settings\.json"; then
  exit 0
fi

# /execute — execution-intent keyword AND an active plan with unfinished steps.
#
# Plan resolution delegated to active-plan-resolver.sh (Pass B F001.S2).
# Resolver handles: home + repo .bdc/plans union, INDEX.md status=active
# preference, mtime <7d, unfinished `- [ ]` filter, exclude INDEX/_archive.
# Hook only decides whether to fire the hint based on candidate count.
if printf '%s' "$prompt" | grep -qiE "开始做|做吧|^go$|^start$|执行|跑起来|走起"; then
  resolver="${BDC_HOME:-$HOME/.bdc}/scripts/active-plan-resolver.sh"
  if [ ! -x "$resolver" ]; then
    exit 0   # resolver missing → fail-closed silently, never block the prompt
  fi
  candidates=$(bash "$resolver" --list 2>/dev/null)
  candidate_count=$(printf '%s\n' "$candidates" | grep -cv '^$')
  # ≥2 candidates → suppress hint to avoid steering builder toward the wrong plan.
  if [ "$candidate_count" -ge 2 ]; then
    printf '[skill-trigger] suppressed: %d candidate plans, ambiguous\n' "$candidate_count" >&2
    exit 0
  fi
  if [ "$candidate_count" -eq 1 ]; then
    cat <<'HINT'
[HOOK · skill-trigger] Heads up: prompt contains execution-intent keywords AND at least one recently-modified plan in ${BDC_HOME:-$HOME/.bdc}/plans/ has unfinished `- [ ]` steps. If builder's intent is to execute a plan, consider invoking /execute:
  - Read the active plan, take the next `- [ ]` step
  - Look up the `— <role>` tag in ${BDC_HOME:-$HOME/.bdc}/standards/model-router.md to dispatch
  - For coding/chore/docs/research/batch roles: dispatch via codex exec / Agent / lmstudio (do NOT write production code yourself)
  - Iron Law: NO COMPLETION CLAIMS WITHOUT FRESH VERIFICATION EVIDENCE
  - After verify passes: git commit (atomic) → flip `- [ ]` to `- [x]` → next step

If the intent is unrelated (e.g. "go grab coffee", conversational acknowledgement), ignore this hint and answer normally.
HINT
    exit 0
  fi
fi

exit 0
