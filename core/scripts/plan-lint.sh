#!/usr/bin/env bash
# plan-lint — pre-execution validator for /execute-targeted exec-plan files.
#
# Built per BDC-0427 Pass B F002.S1. Catches the 5 failure modes
# captured in `${BDC_HOME:-$HOME/.bdc}/standards/debugging.md` § "Plan authoring / /execute
# execution":
#
#   1. verify pattern off-by-character vs. actual file content
#      → check (6): for each step's verify grep pattern, locate the
#        target file from the step description and run the grep; warn
#        on 0 matches.
#   2. aggregate-grep enumeration leaks — soft warning only at this
#      stage; full forbidden-phrasings list is post-Pass-B.
#   3. legacy-comment trips own anti-grep verify — partial coverage:
#      check (6) re-runs the grep, and a future enhancement can flag
#      when the same step writes content matching its own anti-grep.
#   4. gitignore sequencing — check (7): if a step description names
#      a file path that `git check-ignore` reports ignored, warn that
#      a whitelist step is missing earlier in the plan.
#   5. zero-delete prerequisite undocumented — outside scope of plan-lint.
#
# Hard-fail checks (1)-(5):
#   1. step format `- \[[ x]\] ... ← verify: ... — <role>`
#   2. role ∈ 7-enum
#   3. verify command non-empty
#   4. plan body MUST NOT mention specific model versions
#   5. granularity declaration line at top (wording-agnostic; `^> Granularity:` prefix)
#   6. required governance sections present
#   7. coding steps have a non-empty Per-step oracle_source row
#   8. atomic-plan-core-v1 plans include Frozen decisions / Deferred decisions
#   9. atomic-plan-core-v1 coding steps have a non-empty Per-step stop condition
#
# Soft-warn checks (6)-(7):
#   6. verify-grep alignment (Lesson 1+2)
#   7. gitignore-sequence detection (Lesson 4)
#   8. older unmarked plans missing Frozen decisions / Deferred decisions
#   9. security/migration/interface-contract keyword steps missing stop conditions
#
# Exit codes:
#   0  no hard-fail; soft warnings only (or none)
#   1  one or more hard-fail check failed
#   2  usage error / file not readable
#
# Usage:
#   plan-lint.sh <plan.md>
#   plan-lint.sh --self-test

set -uo pipefail

ROLES_ENUM='orchestration|review|coding|chore|docs|research|batch'
FORBIDDEN_MODELS_RE='Codex GPT-5\.5|Sonnet 4\.6|Codex Spark|Opus 4\.7|Qwen3-Coder-Next|gpt-5\.3-codex-spark'
ALLOWED_STEP_TAGS='source-driven|security-sensitive|interface|adr|deprecation|simplify-required|debug-required'
REQUIRED_SECTIONS=(
  "Goal"
  "Background & Judgment"
  "Assumptions"
  "Alternatives Considered"
  "Delivery Plan"
  "Commit Policy"
  "Success Conditions"
  "Falsification / Stop Conditions"
  "Features"
  "Decision Log"
  "Open Questions"
)
ATOMIC_PLAN_CORE_SCHEMA="atomic-plan-core-v1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "${MODEL_ROUTER_FILE:-}" ]; then
  for candidate in \
    "${BDC_HOME:-$HOME/.bdc}/standards/model-router.md" \
    "$SCRIPT_DIR/../standards/model-router.md" \
    "$SCRIPT_DIR/../../core/standards/model-router.md"
  do
    if [ -f "$candidate" ]; then
      MODEL_ROUTER_FILE="$candidate"
      break
    fi
  done
  MODEL_ROUTER_FILE="${MODEL_ROUTER_FILE:-${BDC_HOME:-$HOME/.bdc}/standards/model-router.md}"
fi

# ── helpers ────────────────────────────────────────────────────────

err() { printf '\033[31m✗\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[33m⚠\033[0m %s\n' "$*" >&2; }
ok() { printf '\033[32m✓\033[0m %s\n' "$*"; }

# ── checks ─────────────────────────────────────────────────────────

# check(1): every `- [ ]` / `- [x]` step matches step format regex.
# Returns: number of malformed steps to stdout; lists offending lines via err().
check_step_format() {
  local plan="$1"
  local fail=0
  local lineno=0
  while IFS= read -r line; do
    lineno=$((lineno+1))
    case "$line" in
      '- [ ] '*|'- [x] '*)
        if ! printf '%s' "$line" | grep -qE "← verify: .+ — ($ROLES_ENUM)\b"; then
          err "step format L$lineno: missing/malformed '← verify: <cmd> — <role>' tail"
          err "  $line"
          fail=$((fail+1))
        fi
        ;;
    esac
  done < "$plan"
  echo "$fail"
}

# check(2): role ∈ 7-enum. (Covered transitively by check_step_format's
# regex requiring role at end; this check exists separately to catch
# typos in the role token explicitly.)
check_role_enum() {
  local plan="$1"
  local fail=0
  while IFS= read -r line; do
    case "$line" in
      '- [ ] '*|'- [x] '*)
        # Extract the trailing role token after final em-dash.
        local role
        role=$(printf '%s' "$line" | sed -E 's/.*— ([a-z]+)[[:space:]]*$/\1/')
        if [ -n "$role" ] && [ "$role" != "$line" ]; then
          if ! printf '%s' "$role" | grep -qE "^($ROLES_ENUM)$"; then
            err "role enum: '$role' not in {$ROLES_ENUM}"
            err "  $line"
            fail=$((fail+1))
          fi
        fi
        ;;
    esac
  done < "$plan"
  echo "$fail"
}

# check(3): verify command non-empty.
check_verify_nonempty() {
  local plan="$1"
  local fail=0
  while IFS= read -r line; do
    case "$line" in
      '- [ ] '*|'- [x] '*)
        # Extract verify between ← verify: and trailing — <role>.
        local verify
        verify=$(printf '%s' "$line" | sed -nE 's/.*← verify: (.+) — ('"$ROLES_ENUM"').*/\1/p')
        verify=$(printf '%s' "$verify" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')
        if [ -z "$verify" ]; then
          err "verify empty:"
          err "  $line"
          fail=$((fail+1))
        fi
        ;;
    esac
  done < "$plan"
  echo "$fail"
}

# check(4): plan steps must not assign work to specific model versions.
# Scope: only the `description` portion of `- [ ]` / `- [x]` step lines
# (text before `← verify:`). Prose elsewhere (Background, Decision Log,
# Open Questions, Reviewer verdict, failure-mode tables, verify regex
# patterns that legitimately filter on model names) is allowed.
# Rationale: the rule "Plans specify role only, never model version"
# applies to executor assignment, not to documentation discussing models.
check_no_model_versions() {
  local plan="$1"
  local fail=0
  while IFS= read -r line; do
    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac
    # Description = text before ← verify: (or whole line if no verify).
    local description
    description=$(printf '%s' "$line" | sed -E 's/^- \[[ x]\][[:space:]]*//; s/← verify:.*$//')
    if printf '%s' "$description" | grep -qE "$FORBIDDEN_MODELS_RE"; then
      err "step description names a specific model (use role tag, not model):"
      err "  $line"
      fail=$((fail+1))
    fi
  done < "$plan"
  echo "$fail"
}

# check(5): granularity declaration line present at top (wording-agnostic).
check_granularity_header() {
  local plan="$1"
  if head -10 "$plan" | grep -qE '^> Granularity:'; then
    echo 0
  else
    err "missing '> Granularity:' declaration in first 10 lines"
    echo 1
  fi
}

# check(8) [HARD, v8 Bug 3]: Target root must be declared in plan-top region
# (above the first '## ' heading) and must be resolvable by git.
check_target_root() {
  local plan="$1"
  local target_root
  target_root=$(awk '
    /^## / { exit }
    /^> Target root:[[:space:]]/ {
      sub(/^> Target root:[[:space:]]+/, "")
      sub(/[[:space:]]+$/, "")
      print
      exit
    }
  ' "$plan")

  if [ -z "$target_root" ]; then
    err "missing '> Target root: <abs path>' line in plan-top region (above first '## ' heading)"
    err "  see standards/plan-management.md § 'Required field: > Target root:'"
    echo 1
    return
  fi

  # Skip placeholder values commonly used in templates
  case "$target_root" in
    '<'*'>'|'{'*'}')
      err "'> Target root:' looks like a placeholder ($target_root); replace with a real absolute path"
      echo 1
      return ;;
  esac

  if ! git -C "$target_root" rev-parse --show-toplevel >/dev/null 2>&1; then
    err "'> Target root: $target_root' is not inside a git repo (git -C ... rev-parse --show-toplevel failed)"
    echo 1
    return
  fi

  echo 0
}

# check(9) [HARD]: executable plans must include governance sections.
check_required_sections() {
  local plan="$1"
  local fail=0
  local section
  for section in "${REQUIRED_SECTIONS[@]}"; do
    if ! grep -qE "^## ${section}$" "$plan"; then
      err "missing required section: ## $section"
      fail=$((fail+1))
    fi
  done
  echo "$fail"
}

# check(13) [HARD for malformed tags, ADVISORY for missing coding tags]:
# Sub-skill tags must be from the whitelist and must appear before `← verify:`.
check_step_tags() {
  local plan="$1"
  local fail=0
  local line lineno=0

  while IFS= read -r line; do
    lineno=$((lineno+1))
    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac

    local description verify_and_after role
    description=$(printf '%s' "$line" | sed -E 's/^- \[[ x]\][[:space:]]*//; s/← verify:.*$//')
    verify_and_after=$(printf '%s' "$line" | sed -nE 's/^.*← verify:(.*)$/\1/p')
    role=$(printf '%s' "$line" | sed -nE 's/.*— ([a-z]+)[[:space:]]*$/\1/p')

    if printf '%s' "$verify_and_after" | grep -qE '\[('"$ALLOWED_STEP_TAGS"')\]'; then
      err "step tag position L$lineno: tags must appear before '← verify:'"
      err "  $line"
      fail=$((fail+1))
    fi

    local tag found_allowed=0
    while IFS= read -r tag; do
      [ -z "$tag" ] && continue
      tag="${tag#[}"
      tag="${tag%]}"
      if printf '%s' "$tag" | grep -qE "^($ALLOWED_STEP_TAGS)$"; then
        found_allowed=1
      elif printf '%s' "$tag" | grep -qE '^[a-z][a-z0-9-]*$'; then
        err "unknown step tag L$lineno: [$tag] not in {$ALLOWED_STEP_TAGS}"
        err "  $line"
        fail=$((fail+1))
      fi
    done < <(printf '%s\n' "$description" | grep -oE '\[[a-z][a-z0-9-]*\]' || true)

    if [ "$role" = "coding" ] && [ "$found_allowed" -eq 0 ]; then
      warn "coding step has no sub-skill tag (advisory): L$lineno"
      warn "  $line"
    fi
  done < "$plan"

  echo "$fail"
}

# check(14) [ADVISORY for missing section, HARD for unsplit L step]:
# Task Sizing should exist in new plans. If an L-sized row exists, it must
# explicitly justify why it is not split.
check_task_sizing() {
  local plan="$1"
  local fail=0

  if ! grep -qE '^## Task Sizing$' "$plan"; then
    warn "missing ## Task Sizing (advisory for older plans)"
    echo 0
    return
  fi

  while IFS= read -r row; do
    case "$row" in
      '|'*) ;;
      *) continue ;;
    esac
    local step size lower
    step=$(printf '%s' "$row" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2}')
    size=$(printf '%s' "$row" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $3); print $3}')
    lower=$(printf '%s' "$row" | tr '[:upper:]' '[:lower:]')
    case "$step" in
      Step|'---'|'') continue ;;
    esac
    if [ "$size" = "L" ] && ! printf '%s' "$lower" | grep -q 'why not split'; then
      err "Task Sizing row marks $step as L without 'Why not split:' rationale"
      err "  $row"
      fail=$((fail+1))
    fi
  done < <(awk '
    /^## Task Sizing$/ { in_section=1; next }
    /^## / && in_section { exit }
    in_section { print }
  ' "$plan")

  echo "$fail"
}

role_family() {
  local role="$1"
  [ -f "$MODEL_ROUTER_FILE" ] || return 1
  awk -v role="$role" '
    /^```yaml$/ { in_yaml=1; next }
    /^```$/ && in_yaml { exit }
    in_yaml && $1 == role ":" {
      if (match($0, /family:[[:space:]]*[^ }]+/)) {
        v=substr($0, RSTART, RLENGTH)
        sub(/^family:[[:space:]]*/, "", v)
        print v
        exit
      }
    }
  ' "$MODEL_ROUTER_FILE"
}

# check(15) [HARD when families are parseable]:
# Plan-driven writer roles should differ from the review role family.
check_cross_model_families() {
  local plan="$1"
  local fail=0
  local review_family
  review_family=$(role_family review || true)

  if [ -z "$review_family" ]; then
    warn "cross-model family check skipped: cannot parse review family from $MODEL_ROUTER_FILE"
    echo 0
    return
  fi

  local line lineno=0
  while IFS= read -r line; do
    lineno=$((lineno+1))
    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac

    local role writer_family
    role=$(printf '%s' "$line" | sed -nE 's/.*— ([a-z]+)[[:space:]]*$/\1/p')
    case "$role" in
      coding|chore|docs) ;;
      *) continue ;;
    esac

    writer_family=$(role_family "$role" || true)
    if [ -z "$writer_family" ]; then
      warn "cross-model family check skipped for role '$role': cannot parse writer family"
      continue
    fi
    if [ "$writer_family" = "$review_family" ]; then
      err "cross-model family violation L$lineno: writer role '$role' and review are both family '$review_family'"
      err "  $line"
      fail=$((fail+1))
    fi
  done < "$plan"

  echo "$fail"
}

plan_schema() {
  local plan="$1"
  awk '
    /^## / { exit }
    /^> Plan schema:[[:space:]]/ {
      sub(/^> Plan schema:[[:space:]]+/, "")
      sub(/[[:space:]]+$/, "")
      print
      exit
    }
  ' "$plan"
}

is_atomic_plan_core_v1() {
  local plan="$1"
  [ "$(plan_schema "$plan")" = "$ATOMIC_PLAN_CORE_SCHEMA" ]
}

background_has_line() {
  local plan="$1"
  local wanted="$2"
  awk '
    /^## Background & Judgment$/ { in_section=1; next }
    /^## / && in_section { exit }
    in_section { print }
  ' "$plan" | grep -qE "^${wanted}([[:space:]].*)?$"
}

# check(11) [HARD for atomic-plan-core-v1, SOFT otherwise]:
# Background & Judgment must declare execution-window decisions explicitly.
check_frozen_decisions() {
  local plan="$1"
  local missing=0

  if ! background_has_line "$plan" "Frozen decisions:"; then
    missing=$((missing+1))
  fi
  if ! background_has_line "$plan" "Deferred decisions:"; then
    missing=$((missing+1))
  fi

  [ "$missing" -eq 0 ] && { echo 0; return; }

  if is_atomic_plan_core_v1 "$plan"; then
    err "atomic-plan-core-v1 missing Frozen decisions: and/or Deferred decisions: inside ## Background & Judgment"
    echo "$missing"
  else
    warn "missing Frozen decisions: and/or Deferred decisions: inside ## Background & Judgment (advisory for unmarked legacy plans)"
    echo 0
  fi
}

extract_oracle_source_value() {
  local plan="$1"
  local step="$2"
  local row
  row=$(awk -v marker='^## Per-step oracle_source' '
    $0 ~ marker { in_section=1; next }
    /^## / && in_section { in_section=0 }
    in_section { print }
  ' "$plan" | awk -F'|' -v step="$step" '
    NF >= 3 {
      key=$2
      gsub(/^[ \t]+|[ \t]+$/, "", key)
      if (key == step) {
        print
        exit
      }
    }
  ')

  [ -z "$row" ] && return 0
  printf '%s' "$row" | sed -nE 's/.*`([^`]*)`.*/\1/p'
}

oracle_source_invalid() {
  local value="$1"
  local lower
  lower=$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')

  case "$lower" in
    ""|"none"|"n/a"|"na"|"tbd"|"todo"|"not applicable"|"not-applicable"|"inferred from implementation"|"inferred from new implementation"|"implementation"|"ai judgment"|"agent judgment")
      return 0
      ;;
  esac

  if printf '%s' "$lower" | grep -qE 'inferred from (new )?implementation|implementing agent|agent thinks|no external source'; then
    return 0
  fi

  return 1
}

# check(10) [HARD]: every coding step needs a Per-step oracle_source row.
# The row must use combined id form (F001.S1) and a backtick-wrapped,
# non-placeholder external source. This enforces atomic_rd_framework.md §3.5
# at plan time instead of relying on the implementing agent's memory.
check_coding_oracle_sources() {
  local plan="$1"
  local fail=0
  local current_feature="" lineno=0 line

  while IFS= read -r line; do
    lineno=$((lineno+1))

    if printf '%s' "$line" | grep -qE '^### F[0-9]{3}:'; then
      current_feature=$(printf '%s' "$line" | sed -nE 's/^### (F[0-9]{3}):.*/\1/p')
      continue
    fi

    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac

    local step_id role combined value
    step_id=$(printf '%s' "$line" | sed -nE 's/^- \[[ x]\] (S[0-9]+):.*/\1/p')
    role=$(printf '%s' "$line" | sed -nE 's/.*— ([a-z]+)[[:space:]]*$/\1/p')

    [ "$role" = "coding" ] || continue
    if [ -z "$current_feature" ] || [ -z "$step_id" ]; then
      # Step-format checks will report the malformed structure.
      continue
    fi

    combined="${current_feature}.${step_id}"
    value=$(extract_oracle_source_value "$plan" "$combined")
    if oracle_source_invalid "$value"; then
      err "oracle_source missing/invalid for coding step $combined (L$lineno)"
      err "  add row under '## Per-step oracle_source': | $combined | \`<external source>\` |"
      fail=$((fail+1))
    fi
  done < "$plan"

  echo "$fail"
}

extract_stop_condition_value() {
  local plan="$1"
  local step="$2"
  local row
  row=$(awk -v marker='^## Per-step stop conditions' '
    $0 ~ marker { in_section=1; next }
    /^## / && in_section { in_section=0 }
    in_section { print }
  ' "$plan" | awk -F'|' -v step="$step" '
    NF >= 3 {
      key=$2
      gsub(/^[ \t]+|[ \t]+$/, "", key)
      if (key == step) {
        print
        exit
      }
    }
  ')

  [ -z "$row" ] && return 0
  printf '%s' "$row" | sed -nE 's/.*`([^`]*)`.*/\1/p'
}

stop_condition_invalid() {
  local value="$1"
  local lower
  lower=$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')

  case "$lower" in
    ""|"none"|"n/a"|"na"|"tbd"|"todo"|"not applicable"|"not-applicable"|"be careful"|"careful"|"unknown")
      return 0
      ;;
  esac

  return 1
}

# check(12) [HARD for atomic-plan-core-v1 coding steps, SOFT for keyword risk]:
# Coding steps need per-step stop conditions in the new schema. Security,
# migration, and interface-contract keyword matches stay advisory until plans
# carry a reliable step-kind field.
check_per_step_stop_conditions() {
  local plan="$1"
  local fail=0
  local current_feature="" lineno=0 line atomic=""

  if is_atomic_plan_core_v1 "$plan"; then
    atomic="1"
  fi

  while IFS= read -r line; do
    lineno=$((lineno+1))

    if printf '%s' "$line" | grep -qE '^### F[0-9]{3}:'; then
      current_feature=$(printf '%s' "$line" | sed -nE 's/^### (F[0-9]{3}):.*/\1/p')
      continue
    fi

    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac

    local step_id role combined value description
    step_id=$(printf '%s' "$line" | sed -nE 's/^- \[[ x]\] (S[0-9]+):.*/\1/p')
    role=$(printf '%s' "$line" | sed -nE 's/.*— ([a-z]+)[[:space:]]*$/\1/p')
    description=$(printf '%s' "$line" | sed -E 's/← verify:.*$//')

    if [ -z "$current_feature" ] || [ -z "$step_id" ]; then
      continue
    fi

    combined="${current_feature}.${step_id}"
    value=$(extract_stop_condition_value "$plan" "$combined")

    if [ "$role" = "coding" ] && stop_condition_invalid "$value"; then
      if [ -n "$atomic" ]; then
        err "stop condition missing/invalid for atomic-plan-core-v1 coding step $combined (L$lineno)"
        err "  add row under '## Per-step stop conditions': | $combined | \`<stop condition>\` |"
        fail=$((fail+1))
      else
        warn "stop condition missing for coding step $combined (advisory for unmarked legacy plans)"
      fi
      continue
    fi

    if stop_condition_invalid "$value" && printf '%s' "$description" | grep -qiE 'security|migration|interface[- ]?contract|interface-risk'; then
      warn "per-step stop condition advisory: risky keyword step $combined has no stop-condition row"
      warn "  step: $(printf '%.80s' "$line")..."
    fi
  done < "$plan"

  echo "$fail"
}

# check(6) [SOFT]: verify-grep alignment.
# For each step whose verify contains `grep -q[EF]? "X" <path>`, locate
# <path> (must look like ${BDC_HOME:-$HOME/.bdc}/...) and run the grep. Warn if the
# positive form returns 0 matches.
#
# Two important boundaries:
#   - Negative form `! grep -q "X" PATH` is the OPPOSITE assertion
#     ("X must NOT be present"). Running our positive grep against it
#     would warn whenever the cleanup succeeded — exactly backwards.
#     SKIP any match whose preceding token is `!`.
#   - `-qF` flag means fixed-string mode in the original verify.
#     Re-run with `grep -F` to preserve literal semantics; otherwise
#     special characters in `<pattern>` could be re-interpreted as
#     regex when the original verify treated them as literals.
check_verify_grep_alignment() {
  local plan="$1"
  while IFS= read -r line; do
    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac
    local verify
    verify=$(printf '%s' "$line" | sed -nE 's/.*← verify: (.+) — ('"$ROLES_ENUM"').*/\1/p')
    [ -z "$verify" ] && continue
    # Match `(! )?grep -q[EF]? "PATTERN" PATH`. Capture the leading `!`
    # if present so we know whether this is a negative assertion.
    while IFS= read -r match; do
      local negated="" flag pattern path expanded grep_args
      # Detect leading `! ` (with following space).
      case "$match" in
        '! '*)
          negated="1"
          match="${match#! }"
          ;;
      esac
      flag=$(printf '%s' "$match" | sed -nE 's/^grep -q([EF]?).*/\1/p')
      pattern=$(printf '%s' "$match" | sed -nE 's/^grep -q[EF]?[[:space:]]+"([^"]+)"[[:space:]]+([^[:space:]]+).*/\1/p')
      path=$(printf '%s' "$match" | sed -nE 's/^grep -q[EF]?[[:space:]]+"([^"]+)"[[:space:]]+([^[:space:]]+).*/\2/p')
      [ -z "$pattern" ] && continue
      [ -z "$path" ] && continue
      [ -n "$negated" ] && continue   # Negative assertion: presence-not-found is the goal, never warn.
      expanded="${path/#~/$HOME}"
      [ -f "$expanded" ] || continue
      # Re-run with the same flag the verify used (-F for fixed-string,
      # -E for extended regex, default basic regex). This avoids
      # falsely re-interpreting literals as regex.
      case "$flag" in
        F) grep_args=(-qF) ;;
        E) grep_args=(-qE) ;;
        *) grep_args=(-q) ;;
      esac
      if ! grep "${grep_args[@]}" "$pattern" "$expanded" 2>/dev/null; then
        warn "verify-grep alignment: pattern '$pattern' not found in $path"
        warn "  step: $(printf '%.80s' "$line")..."
      fi
    done < <(printf '%s\n' "$verify" | grep -oE '!?[[:space:]]?grep -q[EF]?[[:space:]]+"[^"]+"[[:space:]]+[^[:space:]&|;]+')
  done < "$plan"
  return 0
}

# check(7) [SOFT]: gitignore sequencing.
# For each step description mentioning a path to "Create" / "create",
# check if that path is currently `git check-ignore`d. If yes, warn.
check_gitignore_sequencing() {
  local plan="$1"
  while IFS= read -r line; do
    case "$line" in
      '- [ ] '*|'- [x] '*) ;;
      *) continue ;;
    esac
    # Heuristic: only flag steps that say "Create `${BDC_HOME:-$HOME/.bdc}/.../...`".
    if printf '%s' "$line" | grep -qiE 'create[[:space:]]+`[~/]'; then
      local path
      path=$(printf '%s' "$line" | sed -nE 's/.*[Cc]reate[[:space:]]+`([^`]+)`.*/\1/p')
      [ -z "$path" ] && continue
      local expanded="${path/#~/$HOME}"
      ( cd "${BDC_HOME:-$HOME/.bdc}" 2>/dev/null && git check-ignore "${expanded#${BDC_HOME:-$HOME/.bdc}/}" >/dev/null 2>&1 ) || continue
      warn "gitignore-sequence: '$path' is currently ignored — needs whitelist commit before this step"
      warn "  step: $(printf '%.80s' "$line")..."
    fi
  done < "$plan"
  return 0
}

# ── main ───────────────────────────────────────────────────────────

lint_plan() {
  local plan="$1"
  if [ ! -f "$plan" ]; then
    printf 'plan file not found: %s\n' "$plan" >&2
    return 2
  fi
  local total_fail=0
  local n
  n=$(check_step_format "$plan");        total_fail=$((total_fail + n))
  n=$(check_role_enum "$plan");          total_fail=$((total_fail + n))
  n=$(check_verify_nonempty "$plan");    total_fail=$((total_fail + n))
  n=$(check_no_model_versions "$plan");  total_fail=$((total_fail + n))
  n=$(check_granularity_header "$plan"); total_fail=$((total_fail + n))
  n=$(check_target_root "$plan");        total_fail=$((total_fail + n))
  n=$(check_required_sections "$plan");  total_fail=$((total_fail + n))
  n=$(check_step_tags "$plan");          total_fail=$((total_fail + n))
  n=$(check_task_sizing "$plan");        total_fail=$((total_fail + n))
  n=$(check_cross_model_families "$plan"); total_fail=$((total_fail + n))
  n=$(check_coding_oracle_sources "$plan"); total_fail=$((total_fail + n))
  n=$(check_frozen_decisions "$plan");   total_fail=$((total_fail + n))
  n=$(check_per_step_stop_conditions "$plan"); total_fail=$((total_fail + n))
  check_verify_grep_alignment "$plan"
  check_gitignore_sequencing "$plan"
  if [ "$total_fail" -eq 0 ]; then
    ok "plan-lint OK: $(basename "$plan")"
    return 0
  else
    err "plan-lint: $total_fail hard-fail check(s) — fix before /execute"
    return 1
  fi
}

# ── self-test ──────────────────────────────────────────────────────

mode_self_test() {
  local tmp pass=0 fail_count=0
  tmp=$(mktemp -d) || { echo "self-test: mktemp failed" >&2; return 1; }
  trap 'rm -rf "$tmp"' RETURN

  # Create a self-contained git repo to use as target_root for fixtures.
  # Self-test must NOT depend on ${BDC_HOME:-$HOME/.bdc} or any external repo existing.
  # (Found by a Linux release check without ${BDC_HOME:-$HOME/.bdc} available.)
  local TARGET_REPO="$tmp/target-repo"
  mkdir -p "$TARGET_REPO"
  git -C "$TARGET_REPO" init -q
  git -C "$TARGET_REPO" config user.email t@t
  git -C "$TARGET_REPO" config user.name t

  # case 1: clean plan passes
  cat > "$tmp/clean.md" <<CLEAN
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Per-step oracle_source
| Step | oracle_source |
|------|---------------|
| F001.S1 | \`self-test fixture: expected /etc/hosts exists on POSIX systems\` |

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Edit \`/etc/hosts\` ← verify: \`test -f /etc/hosts\` — coding

## Decision Log
- Fixture.

## Open Questions
- None.
CLEAN
  if bash "$0" "$tmp/clean.md" >/dev/null 2>&1; then
    pass=$((pass+1))
  else
    err "self-test case1: clean plan should pass"
    fail_count=$((fail_count+1))
  fi

  # case 2: missing granularity header → fail
  cat > "$tmp/no-gran.md" <<'NOGRAN'
# Test
## Goal
none.
NOGRAN
  if bash "$0" "$tmp/no-gran.md" >/dev/null 2>&1; then
    err "self-test case2: missing granularity should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 3: invalid role → fail
  cat > "$tmp/bad-role.md" <<BADROLE
# Test
> Granularity: foo
> Target root: $TARGET_REPO
- [ ] S1: do thing ← verify: \`true\` — magician
BADROLE
  if bash "$0" "$tmp/bad-role.md" >/dev/null 2>&1; then
    err "self-test case3: invalid role should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 4: model version mentioned IN A STEP DESCRIPTION → fail
  # (prose mentions are now allowed; only step assignment is checked)
  cat > "$tmp/model.md" <<MODEL
# Test
> Granularity: foo
> Target root: $TARGET_REPO
- [ ] S1: dispatch to Codex GPT-5.5 ← verify: \`true\` — coding
MODEL
  if bash "$0" "$tmp/model.md" >/dev/null 2>&1; then
    err "self-test case4: model version in step description should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 5: empty verify → fail
  cat > "$tmp/empty-verify.md" <<EMPTY
# Test
> Granularity: foo
> Target root: $TARGET_REPO
- [ ] S1: do thing ← verify:  — chore
EMPTY

  # case 6: missing Target root → fail (v8 Bug 3)
  cat > "$tmp/no-root.md" <<'NOROOT'
# Test
> Granularity: foo
## Goal
- [ ] S1: do thing ← verify: `true` — chore
NOROOT
  if bash "$0" "$tmp/no-root.md" >/dev/null 2>&1; then
    err "self-test case6: missing Target root should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 7: Target root not a git repo → fail
  cat > "$tmp/bad-root.md" <<BADROOT
# Test
> Granularity: foo
> Target root: /tmp/definitely-not-a-git-repo-$$
## Goal
- [ ] S1: do thing ← verify: \`true\` — chore
BADROOT
  if bash "$0" "$tmp/bad-root.md" >/dev/null 2>&1; then
    err "self-test case7: non-git Target root should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 8: Target root inside a ## section (after first heading) → ignored, treated as missing
  cat > "$tmp/root-after-heading.md" <<ROOTAFTER
# Test
> Granularity: foo
## Goal
> Target root: $TARGET_REPO
- [ ] S1: do thing ← verify: \`true\` — chore
ROOTAFTER
  if bash "$0" "$tmp/root-after-heading.md" >/dev/null 2>&1; then
    err "self-test case8: Target root after first '## ' should be ignored (parser scope = plan top region)"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 9: missing governance sections → fail
  cat > "$tmp/no-governance.md" <<GOV
# Test
> Granularity: foo
> Target root: $TARGET_REPO

## Goal
Test.

## Features
- [ ] S1: do thing ← verify: \`true\` — chore
GOV
  if bash "$0" "$tmp/no-governance.md" >/dev/null 2>&1; then
    err "self-test case9: missing governance sections should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 10: coding step without oracle_source → fail
  cat > "$tmp/coding-no-oracle.md" <<NOORACLE
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Add behavior ← verify: \`true\` — coding

## Decision Log
- Fixture.

## Open Questions
- None.
NOORACLE
  if bash "$0" "$tmp/coding-no-oracle.md" >/dev/null 2>&1; then
    err "self-test case10: coding step without oracle_source should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 11: docs-only step without oracle_source → pass
  cat > "$tmp/docs-no-oracle.md" <<DOCSNOORACLE
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
DOCSNOORACLE
  if bash "$0" "$tmp/docs-no-oracle.md" >/dev/null 2>&1; then
    pass=$((pass+1))
  else
    err "self-test case11: docs-only step without oracle_source should pass"
    fail_count=$((fail_count+1))
  fi

  # case 12: planning trigger language is accepted without intent inference.
  # plan-lint validates plan shape; it must not try to infer from arbitrary
  # prose whether a user request should have used a plan.
  cat > "$tmp/trigger-language.md" <<TRIGGERLANG
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
This fixture mentions cross-module work, non-binary success criteria, and interface contract changes.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
TRIGGERLANG
  if bash "$0" "$tmp/trigger-language.md" >/dev/null 2>&1; then
    pass=$((pass+1))
  else
    err "self-test case12: trigger language should not create intent-inference failures"
    fail_count=$((fail_count+1))
  fi

  # case 13: atomic-plan-core-v1 missing Frozen/Deferred decisions → fail
  cat > "$tmp/atomic-missing-frozen.md" <<ATOMICMISS
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO
> Plan schema: atomic-plan-core-v1

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
ATOMICMISS
  if bash "$0" "$tmp/atomic-missing-frozen.md" >/dev/null 2>&1; then
    err "self-test case13: atomic-plan-core-v1 without Frozen/Deferred decisions should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 14: atomic-plan-core-v1 with Frozen/Deferred decisions → pass
  cat > "$tmp/atomic-with-frozen.md" <<ATOMICOK
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO
> Plan schema: atomic-plan-core-v1

## Goal
Test goal.

## Background & Judgment
Local fixture.

Frozen decisions:
- Use fixture repo.

Deferred decisions:
- None.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
ATOMICOK
  if bash "$0" "$tmp/atomic-with-frozen.md" >/dev/null 2>&1; then
    pass=$((pass+1))
  else
    err "self-test case14: atomic-plan-core-v1 with Frozen/Deferred decisions should pass"
    fail_count=$((fail_count+1))
  fi

  # case 15: atomic-plan-core-v1 coding step without stop condition → fail
  cat > "$tmp/atomic-coding-no-stop.md" <<NOSTOP
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO
> Plan schema: atomic-plan-core-v1

## Goal
Test goal.

## Background & Judgment
Local fixture.

Frozen decisions:
- Use fixture repo.

Deferred decisions:
- None.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Per-step oracle_source
| Step | oracle_source |
|------|---------------|
| F001.S1 | \`self-test fixture: coding step requires oracle\` |

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Add behavior ← verify: \`true\` — coding

## Decision Log
- Fixture.

## Open Questions
- None.
NOSTOP
  if bash "$0" "$tmp/atomic-coding-no-stop.md" >/dev/null 2>&1; then
    err "self-test case15: atomic-plan-core-v1 coding step without stop condition should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 16: atomic-plan-core-v1 coding step with stop condition → pass
  cat > "$tmp/atomic-coding-with-stop.md" <<WITHSTOP
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO
> Plan schema: atomic-plan-core-v1

## Goal
Test goal.

## Background & Judgment
Local fixture.

Frozen decisions:
- Use fixture repo.

Deferred decisions:
- None.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Per-step oracle_source
| Step | oracle_source |
|------|---------------|
| F001.S1 | \`self-test fixture: coding step requires oracle\` |

## Per-step stop conditions
| Step | Stop if |
|------|---------|
| F001.S1 | \`The fixture verify command cannot run.\` |

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Add behavior ← verify: \`true\` — coding

## Decision Log
- Fixture.

## Open Questions
- None.
WITHSTOP
  if bash "$0" "$tmp/atomic-coding-with-stop.md" >/dev/null 2>&1; then
    pass=$((pass+1))
  else
    err "self-test case16: atomic-plan-core-v1 coding step with stop condition should pass"
    fail_count=$((fail_count+1))
  fi

  # case 17: risky keyword matches warn only, not hard-fail
  cat > "$tmp/atomic-risky-keyword-no-stop.md" <<RISKYWARN
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO
> Plan schema: atomic-plan-core-v1

## Goal
Test goal.

## Background & Judgment
Local fixture.

Frozen decisions:
- Use fixture repo.

Deferred decisions:
- None.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Document interface contract risk ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
RISKYWARN
  if bash "$0" "$tmp/atomic-risky-keyword-no-stop.md" >/dev/null 2>&1; then
    pass=$((pass+1))
  else
    err "self-test case17: risky keyword stop-condition advisory should not hard-fail"
    fail_count=$((fail_count+1))
  fi

  # case 18: unknown step tag → fail
  cat > "$tmp/unknown-step-tag.md" <<UNKNOWNTAG
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs [made-up] ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
UNKNOWNTAG
  if bash "$0" "$tmp/unknown-step-tag.md" >/dev/null 2>&1; then
    err "self-test case18: unknown step tag should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 19: tag after verify command → fail
  cat > "$tmp/tag-after-verify.md" <<TAGAFTER
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` [source-driven] — docs

## Decision Log
- Fixture.

## Open Questions
- None.
TAGAFTER
  if bash "$0" "$tmp/tag-after-verify.md" >/dev/null 2>&1; then
    err "self-test case19: tag after verify should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 20: L-sized task without Why not split → fail
  cat > "$tmp/l-size-no-split.md" <<LSIZE
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Task Sizing
| Step | Size | Why |
|---|---|---|
| F001.S1 | L | too broad |

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
LSIZE
  if bash "$0" "$tmp/l-size-no-split.md" >/dev/null 2>&1; then
    err "self-test case20: L size without Why not split should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  # case 21: writer/reviewer same family → fail
  cat > "$tmp/same-family-router.md" <<'ROUTER'
# Router

```yaml
roles:
  review: { model: opus, family: anthropic }
  docs:   { model: sonnet, family: anthropic }
```
ROUTER
  cat > "$tmp/same-family-plan.md" <<SAMEFAMILY
# Test Plan

> Granularity: 1 production file/function + at most 1 paired test file.
> Target root: $TARGET_REPO

## Goal
Test goal.

## Background & Judgment
Local fixture.

## Assumptions
- Test repo exists.

## Alternatives Considered
- None needed for a fixture.

## Delivery Plan
- Single self-test phase.

## Commit Policy
- Default: 1 Step = 1 commit + checkbox flip.
- Exceptions: none.

## Success Conditions
- Lint passes.

## Falsification / Stop Conditions
- Stop if lint fails.

## Features

### F001: feature — todo

#### Steps

- [ ] S1: Update docs ← verify: \`true\` — docs

## Decision Log
- Fixture.

## Open Questions
- None.
SAMEFAMILY
  if MODEL_ROUTER_FILE="$tmp/same-family-router.md" bash "$0" "$tmp/same-family-plan.md" >/dev/null 2>&1; then
    err "self-test case21: same-family writer/reviewer should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  if bash "$0" "$tmp/empty-verify.md" >/dev/null 2>&1; then
    err "self-test case5: empty verify should fail"
    fail_count=$((fail_count+1))
  else
    pass=$((pass+1))
  fi

  if [ "$fail_count" -eq 0 ]; then
    echo "self-test OK ($pass cases)"
    return 0
  else
    echo "self-test FAILED ($fail_count of $((pass+fail_count)) cases failed)" >&2
    return 1
  fi
}

# ── entry ──────────────────────────────────────────────────────────

case "${1:-}" in
  --self-test) mode_self_test ;;
  '')
    cat >&2 <<'USAGE'
usage: plan-lint.sh <plan.md>
       plan-lint.sh --self-test

Validates an exec-plan against:
  hard-fail: step format / role enum / verify non-empty / no model versions / granularity declared / target root / required governance sections
  soft-warn: verify-grep alignment (Lesson 1+2) / gitignore sequencing (Lesson 4)

Exit: 0 = no hard-fail (warnings still possible); 1 = hard-fail; 2 = usage / file error.
USAGE
    exit 2
    ;;
  *) lint_plan "$1" ;;
esac
