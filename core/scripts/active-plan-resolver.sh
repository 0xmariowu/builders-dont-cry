#!/usr/bin/env bash
# Active plan resolver — finds plans eligible for /execute execution.
#
# Replaces the inline find/grep logic in skill-trigger-hint.sh and the
# "most recently modified .bdc/plans/*.md" guess in skills/execute/SKILL.md
# Contract section. Built per BDC-0427 Pass B F001.S1.
#
# Resolution rules (in order of precedence):
#   1. Scope = (current git repo's .bdc/plans/) ∪ (${BDC_HOME:-$HOME/.bdc}/plans/) — when
#      cwd is in a git repo and that repo has its own .bdc/plans/, both are
#      scanned; otherwise just home.
#   2. Exclude INDEX.md, _archive/, hidden files.
#   3. Require mtime <7d (filter out long-stale plans).
#   4. Require at least one unfinished `- [ ]` checkbox in the file body.
#   5. Hard-exclude plans whose last INDEX.md row says `done`,
#      `superseded`, `deferred`, `abandoned`, or `archived` (prefix match).
#      Duplicate INDEX rows use last-row-wins precedence.
#   6. Prefer plans whose INDEX.md row says `status=active` or `active-*`
#      (when an INDEX sibling exists). Plans not mentioned in INDEX still
#      eligible — INDEX is not a strict allowlist.
#   7. Sort by mtime desc.
#
# Modes:
#   --list       newline-separated paths to stdout, exit 0 even when empty
#   --single     exit 0 + one path on stdout when exactly 1 candidate;
#                exit 1 + "ambiguous: N candidates" + paths on stderr when ≥2;
#                exit 1 + empty stdout when 0 candidates
#   --self-test  internal smoke test (mktemp git repo + plans, assert behavior)
#                exit 0 on pass, non-zero on fail
#
# Errors: silent stderr noise — never aborts caller.

set -uo pipefail

# ── core resolution ────────────────────────────────────────────────

is_uint() {
  case "${1:-}" in
    ""|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

file_mtime_epoch() {
  local out
  if out=$(stat -f %m "$1" 2>/dev/null) && is_uint "$out"; then
    echo "$out"
    return
  fi
  if out=$(stat -c %Y "$1" 2>/dev/null) && is_uint "$out"; then
    echo "$out"
    return
  fi
  echo 0
}

_resolve_scan_dirs() {
  printf '%s\n' "${BDC_HOME:-$HOME/.bdc}/plans"
  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  if [ -n "$repo_root" ] && [ "$repo_root" != "$HOME" ] && [ -d "$repo_root/.bdc/plans" ]; then
    printf '%s\n' "$repo_root/.bdc/plans"
  fi
}

_index_status_rows() {
  # Print last INDEX status per plan filename as "file<TAB>status".
  # Duplicate rows are common in historical INDEX.md files; the last row
  # wins so an appended correction can supersede older rows.
  local dir="$1"
  local index="$dir/INDEX.md"
  [ -f "$index" ] || return 0
  awk -F '|' '
    /^[[:space:]]*\|/ {
      file = $4
      status = $6
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", file)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", status)
      if (file ~ /\.md$/ && file != "File" && status != "Status") {
        seen[file] = 1
        status_by_file[file] = status
        order[++n] = file
      }
    }
    END {
      for (i = 1; i <= n; i++) {
        file = order[i]
        if (seen[file] && !printed[file]) {
          latest = status_by_file[file]
          # Defer printing until we know this is the last occurrence.
          for (j = i + 1; j <= n; j++) {
            if (order[j] == file) latest = ""
          }
          if (latest != "") {
            print file "\t" latest
            printed[file] = 1
          }
        }
      }
    }
  ' "$index"
}

_index_active_set() {
  # Print active plan filenames (one per line) by scanning sibling INDEX.md
  # for rows whose final Status column starts with 'active'. Match is
  # permissive: 'active', 'active (running)', 'active-executing' all count.
  local dir="$1"
  _index_status_rows "$dir" | awk -F '\t' '$2 ~ /^active/ { print $1 }'
}

_index_excluded_set() {
  # Print filenames whose final INDEX status means "not eligible".
  local dir="$1"
  _index_status_rows "$dir" | awk -F '\t' '$2 ~ /^(done|superseded|deferred|abandoned|archived)/ { print $1 }'
}

_resolve_candidates() {
  # Print candidate plan paths (one per line), preferred candidates first.
  # Strategy: collect all eligible plans across scan dirs, then re-sort so
  # INDEX-active rows come first (within each, mtime desc).
  local scan_dir
  local all_files=""
  while read -r scan_dir; do
    [ -d "$scan_dir" ] || continue
    local index_active
    index_active=$(_index_active_set "$scan_dir")
    local index_excluded
    index_excluded=$(_index_excluded_set "$scan_dir")
    while IFS= read -r -d '' file; do
      local name
      name=$(basename "$file")
      [ "$name" = "INDEX.md" ] && continue
      [[ "$name" == .* ]] && continue
      if [ -n "$index_excluded" ] && printf '%s\n' "$index_excluded" | grep -qFx "$name"; then
        continue
      fi
      grep -qE '^[[:space:]]*-[[:space:]]+\[[[:space:]]\]' "$file" 2>/dev/null || continue
      local mtime
      mtime=$(file_mtime_epoch "$file")
      local prefer=0
      if [ -n "$index_active" ] && printf '%s\n' "$index_active" | grep -qFx "$name"; then
        prefer=1
      fi
      printf '%d\t%d\t%s\n' "$prefer" "$mtime" "$file"
    done < <(find "$scan_dir" -maxdepth 1 -name "*.md" -type f -mtime -7 -print0 2>/dev/null)
  done < <(_resolve_scan_dirs)
}

_emit_paths() {
  # Sort: prefer flag desc, mtime desc; output paths only.
  sort -k1,1nr -k2,2nr | awk -F '\t' '{print $3}'
}

# ── modes ──────────────────────────────────────────────────────────

mode_list() {
  _resolve_candidates | _emit_paths
}

mode_single() {
  local candidates
  candidates=$(_resolve_candidates | _emit_paths)
  local count
  count=$(printf '%s\n' "$candidates" | grep -cv '^$')
  if [ "$count" -eq 0 ]; then
    return 1
  fi
  if [ "$count" -ge 2 ]; then
    printf 'ambiguous: %d candidates\n' "$count" >&2
    printf '%s\n' "$candidates" >&2
    return 1
  fi
  printf '%s\n' "$candidates"
  return 0
}

_is_reviewed_plan() {
  local plan="$1"
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [ -f "$plan" ] || return 1
  bash "$script_dir/plan-review.sh" check --plan "$plan" >/dev/null 2>&1
}

mode_resolve_approved() {
  local candidates approved="" count=0 plan cursor

  if [ -n "${SESSION_PLAN_OVERRIDE:-}" ]; then
    if _is_reviewed_plan "$SESSION_PLAN_OVERRIDE"; then
      printf '%s\n' "$SESSION_PLAN_OVERRIDE"
      return 0
    fi
    return 1
  fi

  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
  cursor="$repo_root/.bdc/state/session-plan"
  if [ -f "$cursor" ]; then
    plan=$(cat "$cursor" 2>/dev/null || true)
    if [ -n "$plan" ] && _is_reviewed_plan "$plan"; then
      printf '%s\n' "$plan"
      return 0
    fi
  fi

  candidates="$(mode_list)"
  while IFS= read -r plan; do
    [ -n "$plan" ] || continue
    if _is_reviewed_plan "$plan"; then
      approved="${approved}${plan}"$'\n'
      count=$((count + 1))
    fi
  done <<< "$candidates"

  if [ "$count" -eq 1 ]; then
    printf '%s\n' "$approved" | sed '/^$/d'
    return 0
  fi
  if [ "$count" -gt 1 ]; then
    printf 'ambiguous: %d approved candidates\n' "$count" >&2
    printf '%s\n' "$approved" >&2
  fi
  return 1
}

mode_self_test() {
  # Smoke: build a fake git repo with plans, verify resolver behavior.
  # HOME is redirected to the tmp dir so the home-scope scan sees only
  # the test plans we put there, not real ${BDC_HOME:-$HOME/.bdc}/plans contents.
  local tmp script
  script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
  tmp=$(mktemp -d) || { echo "self-test: mktemp failed" >&2; return 1; }
  trap 'rm -rf "$tmp"' RETURN
  ( cd "$tmp" && git init -q ) || { echo "self-test: git init failed" >&2; return 1; }
  mkdir -p "$tmp/.bdc/plans"
  # Empty home-scope plans dir under the redirected $HOME.
  mkdir -p "$tmp/user_home/.bdc/plans"

  local run_resolver
  run_resolver() {
    local mode="$1"
    HOME="$tmp/user_home" bash "$script" "$mode" 2>"$tmp/stderr"
  }

  # case 1: single candidate fires
  printf -- "- [ ] T\n" > "$tmp/.bdc/plans/single.md"
  local out_single count_single
  out_single=$(cd "$tmp" && run_resolver --list)
  count_single=$(printf '%s\n' "$out_single" | grep -cv '^$')
  if [ "$count_single" -ne 1 ]; then
    echo "self-test FAIL case1: expected 1 candidate, got $count_single" >&2
    return 1
  fi

  # case 2: --single exits 0
  if ! ( cd "$tmp" && run_resolver --single >/dev/null ); then
    echo "self-test FAIL case2: --single exit non-zero with 1 candidate" >&2
    return 1
  fi

  # case 3: ≥2 candidates → --single exits 1 with stderr "ambiguous"
  printf -- "- [ ] T\n" > "$tmp/.bdc/plans/extra.md"
  if ( cd "$tmp" && run_resolver --single >/dev/null ); then
    echo "self-test FAIL case3: --single exited 0 on multi-candidate" >&2
    return 1
  fi
  if ! grep -q "ambiguous" "$tmp/stderr"; then
    echo "self-test FAIL case3: --single did not emit 'ambiguous'" >&2
    return 1
  fi

  # case 4: completed plan (no `- [ ]`) is excluded
  rm -f "$tmp/.bdc/plans/extra.md"
  printf -- "- [x] T\n" > "$tmp/.bdc/plans/done.md"
  local list_after_done
  list_after_done=$(cd "$tmp" && run_resolver --list)
  if printf '%s\n' "$list_after_done" | grep -qF "done.md"; then
    echo "self-test FAIL case4: completed plan should be excluded" >&2
    return 1
  fi

  # case 5: INDEX inactive statuses are hard-excluded
  printf -- "- [ ] T\n" > "$tmp/.bdc/plans/superseded.md"
  cat > "$tmp/.bdc/plans/INDEX.md" <<'INDEX'
| Project | Date | File | Title | Status |
|---------|------|------|-------|--------|
| BDC | 0428 | single.md | Single | active |
| BDC | 0428 | superseded.md | Old | superseded (→ single.md) |
INDEX
  local list_after_superseded
  list_after_superseded=$(cd "$tmp" && run_resolver --list)
  if printf '%s\n' "$list_after_superseded" | grep -qF "superseded.md"; then
    echo "self-test FAIL case5: superseded INDEX plan should be excluded" >&2
    return 1
  fi

  # case 6: unindexed candidates remain eligible
  printf -- "- [ ] T\n" > "$tmp/.bdc/plans/unindexed.md"
  local list_after_unindexed
  list_after_unindexed=$(cd "$tmp" && run_resolver --list)
  if ! printf '%s\n' "$list_after_unindexed" | grep -qF "unindexed.md"; then
    echo "self-test FAIL case6: unindexed plan should remain eligible" >&2
    return 1
  fi

  # case 7: duplicate INDEX rows use last-row-wins precedence
  printf -- "- [ ] T\n" > "$tmp/.bdc/plans/flip.md"
  printf -- "- [ ] T\n" > "$tmp/.bdc/plans/revive.md"
  cat > "$tmp/.bdc/plans/INDEX.md" <<'INDEX'
| Project | Date | File | Title | Status |
|---------|------|------|-------|--------|
| BDC | 0428 | flip.md | Flip | active |
| BDC | 0428 | flip.md | Flip | done (replaced) |
| BDC | 0428 | revive.md | Revive | superseded (old) |
| BDC | 0428 | revive.md | Revive | active |
INDEX
  local list_after_dupes
  list_after_dupes=$(cd "$tmp" && run_resolver --list)
  if printf '%s\n' "$list_after_dupes" | grep -qF "flip.md"; then
    echo "self-test FAIL case7: last done row should exclude flip.md" >&2
    return 1
  fi
  if ! printf '%s\n' "$list_after_dupes" | grep -qF "revive.md"; then
    echo "self-test FAIL case7: last active row should include revive.md" >&2
    return 1
  fi

  echo "self-test OK (7 cases)"
  return 0
}

# ── entry ──────────────────────────────────────────────────────────

mode=""
root_override=""
write_current=0
SESSION_PLAN_OVERRIDE=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --list|--single|--self-test)
      mode="$1"; shift ;;
    --root)
      root_override="$2"; shift 2 ;;
    --write-current)
      write_current=1; shift ;;
    --session-plan)
      SESSION_PLAN_OVERRIDE="$2"; shift 2 ;;
    *)
      mode="${1:-}"; shift ;;
  esac
done

if [ -n "$root_override" ]; then
  cd "$root_override" || exit 2
fi

case "${mode:-}" in
  --list)       mode_list ;;
  --single)     mode_single ;;
  --self-test)  mode_self_test ;;
  "")
    if [ "$write_current" -eq 1 ]; then
      plan="$(mode_resolve_approved)" || exit $?
      repo_root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
      mkdir -p "$repo_root/.bdc/state"
      printf '%s\n' "$plan" > "$repo_root/.bdc/state/current-plan"
      printf '%s\n' "$plan"
    else
      mode_resolve_approved
    fi
    ;;
  *)
    cat >&2 <<'USAGE'
usage: active-plan-resolver.sh [--root <path>] [--write-current] [--list | --single | --self-test]

  --list       newline-separated paths; exit 0 even when empty
  --single     exit 0 + one path when exactly 1; exit 1 otherwise
  --write-current
               resolve one plan and write .bdc/state/current-plan
  --self-test  internal smoke; exit 0 on pass

Resolution: (current git repo's .bdc/plans/) ∪ (${BDC_HOME:-$HOME/.bdc}/plans/),
exclude INDEX.md / _archive / hidden, mtime <7d, has unfinished `- [ ]`,
hard-exclude INDEX inactive statuses, prefer rows with INDEX status=active,
keep unindexed candidates eligible, sort mtime desc.
USAGE
    exit 2
    ;;
esac
