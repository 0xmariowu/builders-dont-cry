#!/usr/bin/env bash
# session-resume-prompt.sh — render the /pickup candidate list at SessionStart.
#
# Spec: ${BDC_HOME:-$HOME/.bdc}/skills/pickup/SKILL.md (rendering rules + badges + sources).
# Plan: ${BDC_HOME:-$HOME/.bdc}/plans/BDC-0426-handoff-resume-upgrade.md (F004).
#
# Exit codes:
#   0  rendered (or no-op for empty list)
#   2  invalid argument

set -euo pipefail

# Override points for tests (set in bats setup):
#   HANDOFF_BDC_DIR  → defaults to "${BDC_HOME:-$HOME/.bdc}/handoff" (where handoff files live)
#   HANDOFF_PROJ_DIR  → defaults to "$HOME/Projects" (read-only, used to detect
#                       the 🏠 cwd-matches-project badge — handoff files are NOT
#                       loaded from project repos any more)
#   HANDOFF_GH_BIN    → defaults to "gh" (set to "" or stub path in tests)
HANDOFF_BDC_DIR="${HANDOFF_BDC_DIR:-${BDC_HOME:-$HOME/.bdc}/handoff}"
HANDOFF_PROJ_DIR="${HANDOFF_PROJ_DIR:-$HOME/Projects}"
HANDOFF_GH_BIN="${HANDOFF_GH_BIN:-gh}"

# Use ANSI cursor positioning only when stdout is a real TTY. In pipes
# (bats output capture, redirect to file, less, etc.) escapes would render
# as literal junk, so we fall back to pad_visual-based fixed widths.
# Set HANDOFF_USE_ANSI=1 (or 0) to force a mode regardless of TTY.
USE_ANSI="${HANDOFF_USE_ANSI:-}"
if [[ -z "$USE_ANSI" ]]; then
    USE_ANSI=0
    [ -t 1 ] && USE_ANSI=1
fi

usage() {
    cat <<'EOF'
Usage: session-resume-prompt.sh [OPTION]

Render the /pickup candidate list (top 8 active handoffs, time-desc) for
SessionStart hooks to print before the model takes the first prompt.

Options:
  --help        Show this help and exit.
  --dry-run     Print a fixture candidate table (does not scan filesystem).
  --list        Render the boxed candidate table for human reading
                (used by the cc() shell wrapper before claude launches,
                and by the /pickup skill when invoked with no argument).
  --mapping     Emit a machine-readable [resume-candidate-mapping] block
                (used by the /pickup skill internally to resolve digit /
                keyword input → handoff file path). No box, no instructions.
  (no args)     SessionStart-hook mode: emit a single 1-line hint
                ("💡 N active handoff(s). Type /pickup to load.") so the AI
                knows handoffs exist without bloating context with the full
                mapping. The mapping is loaded only when /pickup is invoked.

Sources, sort, badge rules: see ${BDC_HOME:-$HOME/.bdc}/skills/pickup/SKILL.md.
EOF
}

dry_run_fixture() {
    cat <<'EOF'
╭─ /pickup ─ pick a handoff (fixture) ────────────────────────────────╮
│                                                                     │
│  #  topic                              project        last          │
│ ─── ────────────────────────────────  ─────────────  ─────────────  │
│ ★1  cn-en-language-cleanup            example-search     3h ago    🏠   │
│  2  handoff-skill-upgrade             ${BDC_HOME:-$HOME/.bdc}      yesterday      │
│  3  event-summary-routing             knowledge-source        2d ago         │
│  4  lint-edge-case                    ExampleProject      2d ago    🟡   │
│                                                                     │
│  Default: <Enter> = no-load (clean session)                         │
│  Load:    <number>  ·  filter: <keyword>                            │
│                                                                     │
╰─────────────────────────────────────────────────────────────────────╯
EOF
}

# Read a `key: value` line from a handoff frontmatter block. Outputs the
# value (stripped of surrounding quotes/whitespace) to stdout, or empty.
# For UNQUOTED values, also strips trailing YAML inline comments (` # ...`)
# per YAML spec — quoted values keep `#` literal.
read_frontmatter_field() {
    local file="$1"; local key="$2"
    awk -v k="$key" '
        BEGIN { in_fm = 0 }
        /^---[[:space:]]*$/ { fm++; if (fm >= 2) exit; next }
        fm == 1 && $0 ~ "^"k":" {
            sub("^"k":[[:space:]]*", "")
            if ($0 ~ /^["'\'']/) {
                sub(/^["'\'']/, ""); sub(/["'\'']$/, "")
            } else {
                sub(/[[:space:]]+#.*$/, "")
            }
            print; exit
        }
    ' "$file"
}

# Extract the first PR repo from a handoff's `prs:` array. Returns the
# trailing `<repo>` portion of `<owner>/<repo>#<num>`, or empty.
read_first_pr_repo() {
    local file="$1"
    awk '
        /^prs:[[:space:]]*$/ { in_prs = 1; next }
        in_prs && /^[a-zA-Z]/ { in_prs = 0 }
        in_prs && /^[[:space:]]+-[[:space:]]+/ {
            sub(/^[[:space:]]+-[[:space:]]+/, "")
            n = split($0, p, "/"); repo = p[n]
            sub(/#.*/, "", repo); print repo; exit
        }
    ' "$file"
}

# Test 🟡 badge: any open PR in the file's `prs:` has unresolved review
# threads. Returns "yellow" or empty. Network-failure-tolerant.
compute_yellow_badge() {
    local file="$1"
    local cmd="$HANDOFF_GH_BIN"
    [[ -z "$cmd" ]] && return 0
    command -v "$cmd" >/dev/null 2>&1 || return 0
    while read -r pr; do
        [[ -z "$pr" ]] && continue
        local owner_repo num
        owner_repo="${pr%#*}"; num="${pr#*#}"
        local out
        out=$("$cmd" pr view "$num" --repo "$owner_repo" \
            --json reviewThreads 2>/dev/null) || continue
        if printf '%s' "$out" | grep -q '"isResolved":false'; then
            echo "yellow"; return 0
        fi
    done < <(awk '
        /^prs:[[:space:]]*$/ { in_prs = 1; next }
        in_prs && /^[a-zA-Z]/ { in_prs = 0 }
        in_prs && /^[[:space:]]+-[[:space:]]+/ {
            sub(/^[[:space:]]+-[[:space:]]+/, ""); print
        }
    ' "$file")
}

# Humanize a YYYY-MM-DD date + optional file mtime epoch seconds.
# Sliding 24h window from mtime takes precedence over calendar-day delta:
# anything written within the last 24h prints as Nm/Nh ago (or "just now"),
# even if it crossed midnight into a new calendar date. Beyond 24h we fall
# back to calendar arithmetic against the YYYY-MM-DD.
humanize_date() {
    local d="$1"; local mtime_epoch="${2:-}"
    local now; now=$(date +%s)
    if [[ -n "$mtime_epoch" && "$mtime_epoch" =~ ^[0-9]+$ ]]; then
        local age=$(( now - mtime_epoch ))
        # Negative age = mtime is in the future (clock skew, noon-normalized
        # stamp, restored backup). Skip the sliding-window window and fall
        # through to the calendar-day branch below.
        if (( age >= 0 )); then
            if (( age < 60 )); then echo "just now"; return; fi
            if (( age < 3600 )); then echo "$(( age / 60 ))m ago"; return; fi
            if (( age < 86400 )); then echo "$(( age / 3600 ))h ago"; return; fi
        fi
    fi
    local then_ts; then_ts=$(date -j -f "%Y-%m-%d" "$d" +%s 2>/dev/null) || { echo "$d"; return; }
    local day_delta=$(( (now - then_ts) / 86400 ))
    if   (( day_delta <= 0 )); then echo "today"
    elif (( day_delta == 1 )); then echo "yesterday"
    elif (( day_delta < 7 ));  then echo "${day_delta}d ago"
    elif (( day_delta < 28 )); then echo "$((day_delta / 7))w ago"
    else echo "$((day_delta / 30))mo ago"
    fi
}

# Visible-width pad delegated to Python helper (CJK-aware).
pad_visual_batch() {
    python3 "${BDC_HOME:-$HOME/.bdc}/scripts/lib/pad_visual.py"
}

# Read the first non-empty content line under "## Next" in a handoff file.
# Skips heading itself, blank lines, leading list markers (-, *, 1., 2., …).
# Returns empty string if no content.
# Strip markdown markers (** ` [text](url)) so the topic reads like prose.
strip_markdown() {
    local s="$1"
    s="${s//\*\*/}"   # remove bold markers
    s="${s//\`/}"     # remove backticks
    # Replace [text](url) with just text
    s=$(printf '%s' "$s" | sed -E 's/\[([^]]+)\]\([^)]*\)/\1/g')
    printf '%s' "$s"
}

read_schema_b_topic() {
    local file="$1"
    local raw
    raw=$(awk '
        /^## Next[[:space:]]*$/ { in_next=1; next }
        in_next && /^## / { exit }
        in_next && NF > 0 {
            line = $0
            sub(/^[[:space:]]*[-*][[:space:]]+/, "", line)
            sub(/^[[:space:]]*[0-9]+\.[[:space:]]+/, "", line)
            sub(/^[[:space:]]+/, "", line)
            if (length(line) > 0) { print line; exit }
        }
    ' "$file")
    strip_markdown "$raw"
}

# Emit one tab-separated candidate record per line:
#   last_session \t topic \t project \t schema \t path \t branch_or_empty
collect_candidates() {
    local file
    [[ -d "$HANDOFF_BDC_DIR" ]] || return 0
    for file in "$HANDOFF_BDC_DIR"/*.md; do
        [[ -e "$file" ]] || continue
        # Identity stamp: only files explicitly written by /handoff are
        # eligible. The stamp is a fixed `kind: handoff` frontmatter field.
        # Files without it are not pickup candidates, regardless of their
        # other contents — this is the read-side contract that lets us
        # trust /handoff's outputs without parsing markdown bodies.
        local kind; kind=$(read_frontmatter_field "$file" "kind")
        [[ "$kind" == "handoff" ]] || continue
        local status; status=$(read_frontmatter_field "$file" "status")
        # Show active + done (recent work the user might still want to revisit);
        # only superseded hides — those are explicitly archived. mtime-desc
        # sort naturally pushes long-finished done rows down the list.
        [[ "$status" == "superseded" ]] && continue
        local last; last=$(read_frontmatter_field "$file" "last_session")
        [[ -n "$last" ]] || continue
        local slug; slug=$(basename "$file" .md)
        # Topic priority: # Title (frontmatter heading — high-level label,
        # easiest to scan) → ## Next first content line → filename slug.
        local topic; topic=$(awk '/^# / { sub(/^# /, ""); print; exit }' "$file")
        topic=$(strip_markdown "$topic")
        if [[ -z "$topic" ]]; then
            topic=$(read_schema_b_topic "$file")
        fi
        [[ -n "$topic" ]] || topic="$slug"
        local repo; repo=$(read_first_pr_repo "$file")
        local project; project=$(read_frontmatter_field "$file" "project")
        project="${project:-${repo:-shared}}"
        # mtime, with future-mtime fallback to birthtime: a separate flow
        # normalizes some handoff files' mtime to YYYY-MM-DD 12:00, which is
        # in the future for files written today before noon. When that
        # happens, prefer birthtime (macOS `stat -f %B`) so the display
        # reflects when the file was actually created. Linux `stat -c %Y`
        # has no equivalent; the original mtime stands there.
        local mtime; mtime=$(stat -c %Y "$file" 2>/dev/null || stat -f %m "$file" 2>/dev/null || echo "")
        if [[ -n "$mtime" && "$mtime" =~ ^[0-9]+$ ]] && (( mtime > $(date +%s) )); then
            local btime; btime=$(stat -f %B "$file" 2>/dev/null || echo "")
            if [[ -n "$btime" && "$btime" =~ ^[0-9]+$ ]] && (( btime <= $(date +%s) )); then
                mtime="$btime"
            fi
        fi
        # NOTE: branch field set to "-" (placeholder) because bash read -r
        # with IFS=$'\t' collapses consecutive tabs into one separator —
        # an empty middle field would shift the mtime read to the wrong slot.
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$last" "$topic" "$project" "B" "$file" "-" "$mtime"
    done
}

# Render one row of the candidate table. star=1 marks ★, otherwise leading space.
# Each column padded to a fixed visible width via pad_visual.py, with a 4-col
# gap between columns so even if a CJK glyph renders 1-2 cells wider than the
# Unicode east_asian_width spec predicts, the next column's start position is
# never invaded.
#
# Column layout (visible widths): topic=28 + GAP + project=13 + GAP + last=12 +
# GAP + badges=4. Total inside borders: 28+4+13+4+12+4+4 = 69 visible cells.
render_row() {
    local idx="$1"; local star="$2"; local topic="$3"
    local project="$4"; local last_human="$5"; local badges="$6"
    local star_marker=" "
    [[ "$star" == "1" ]] && star_marker="★"
    if (( USE_ANSI == 1 )); then
        # ANSI cursor positioning: each column starts at a fixed cell,
        # regardless of how the terminal renders previous CJK glyphs.
        # Pre-truncate ALL four columns via pad_visual_batch — without it,
        # a long project (e.g. `example-search-smart-search`, or frontmatter
        # with leaked YAML inline-comment) would render past col 70, then
        # cursor returns to col 70 and overprints only a slice; the stale
        # tail past col 92 leaks through the right border.
        local padded
        padded=$(printf '%s\t%d\t%s\t%d\t%s\t%d\t%s\t%d\n' \
            "$topic" 40 "$project" 13 "$last_human" 12 "$badges" 4 \
            | pad_visual_batch)
        local topic_col project_col last_col badges_col
        IFS=$'\t' read -r topic_col project_col last_col badges_col <<<"$padded"
        printf '│ %s%d \033[7G%s\033[53G%s\033[70G%s\033[86G%s\033[92G│\n' \
            "$star_marker" "$idx" "$topic_col" "$project_col" "$last_col" "$badges_col"
    else
        local padded
        padded=$(printf '%s\t%d\t%s\t%d\t%s\t%d\t%s\t%d\n' \
            "$topic" 44 "$project" 13 "$last_human" 12 "$badges" 4 \
            | pad_visual_batch)
        local topic_col project_col last_col badges_col
        IFS=$'\t' read -r topic_col project_col last_col badges_col <<<"$padded"
        printf '│ %s%d  %s    %s    %s    %s │\n' \
            "$star_marker" "$idx" "$topic_col" "$project_col" "$last_col" "$badges_col"
    fi
}

render_table() {
    local records="$1"
    if [[ -z "$records" ]]; then
        echo "(no handoffs — clean session)"
        return 0
    fi
    local cwd; cwd=$(pwd -P)
    local proj_root_canon=""
    if [[ -d "$HANDOFF_PROJ_DIR" ]]; then
        proj_root_canon=$(cd "$HANDOFF_PROJ_DIR" && pwd -P)
    fi
    # Header rows: when ANSI is on, jump to fixed columns; otherwise pad.
    # Title is rainbow-colored per character when stdout is a TTY; falls back
    # to plain text in pipes / non-TTY so escapes don't leak into bats output.
    if (( USE_ANSI == 1 )); then
        local rainbow_title
        rainbow_title=$(python3 -c '
import sys
text = "/pickup ─ pick a handoff"
colors = [91, 93, 92, 96, 94, 95]  # red, yellow, green, cyan, blue, magenta
out = []
for i, ch in enumerate(text):
    out.append(f"\033[1;{colors[i % len(colors)]}m{ch}")
out.append("\033[0m")
sys.stdout.write("".join(out))
')
        printf '╭─ %s ───────────────────────────────────────────────────────────────╮\n' "$rainbow_title"
    else
        echo "╭─ /pickup ─ pick a handoff ───────────────────────────────────────────────────────────────╮"
    fi
    echo "│                                                                                          │"
    if (( USE_ANSI == 1 )); then
        printf '│ %s\033[7G%s\033[53G%s\033[70G%s\033[92G│\n' "#" "topic" "project" "last"
        printf '│ %s\033[7G%s\033[53G%s\033[70G%s\033[92G│\n' "──" "────────────────────────────────────────" "─────────────" "────────────"
    else
        printf '│ %-2s  %-44s    %-13s    %-12s    %-4s │\n' "#" "topic" "project" "last" ""
        printf '│ %-2s  %-44s    %-13s    %-12s    %-4s │\n' "──" "────────────────────────────────────────────" "─────────────" "────────────" "────"
    fi
    local idx=0
    while IFS=$'\t' read -r last topic project _schema path _branch mtime; do
        [[ -z "$last" ]] && continue
        idx=$((idx + 1))
        local last_human; last_human=$(humanize_date "$last" "$mtime")
        local badges=""
        if [[ -n "$proj_root_canon" && "$cwd" == "$proj_root_canon/$project"* ]]; then
            badges="🏠"
        fi
        local y; y=$(compute_yellow_badge "$path") || y=""
        if [[ "$y" == "yellow" ]]; then
            badges="${badges:+$badges }🟡"
        fi
        local star=0; [[ "$idx" == "1" ]] && star=1
        render_row "$idx" "$star" "$topic" "$project" "$last_human" "$badges"
    done <<<"$records"
    # Footer help block. CJK glyphs (操作 / 数字 / 加载 / 关键词 / 跳过) each
    # occupy 2 terminal cells, but bash hardcoded-space padding counts them as
    # 1 — so a literal-space layout puts the right `│` at a different column on
    # every line. In ANSI mode jump to col 92 absolutely; in non-ANSI mode keep
    # the legacy padding (already imperfect under CJK, but no escape support).
    if (( USE_ANSI == 1 )); then
        printf '│\033[92G│\n'
        printf '│  启动 cc 后，在 Claude 提示符里输入：\033[92G│\n'
        printf '│    /pickup N         →  加载第 N 行 (1-8)\033[92G│\n'
        printf '│    /pickup <关键词>  →  按 topic / project 过滤 (例: /pickup launch)\033[92G│\n'
        printf '│    /pickup           →  重新展开本表\033[92G│\n'
        printf '│    (直接打字)        →  忽略 handoff，进干净 session\033[92G│\n'
        printf '│\033[92G│\n'
    else
        echo "│                                                                                          │"
        echo "│  启动 cc 后，在 Claude 提示符里输入：                                                     │"
        echo "│    /pickup N         →  加载第 N 行 (1-8)                                                │"
        echo "│    /pickup <关键词>  →  按 topic / project 过滤 (例: /pickup launch)                     │"
        echo "│    /pickup           →  重新展开本表                                                      │"
        echo "│    (直接打字)        →  忽略 handoff，进干净 session                                      │"
        echo "│                                                                                          │"
    fi
    echo "╰──────────────────────────────────────────────────────────────────────────────────────────╯"
}

emit_session_hint() {
    local count="$1"; local newest_topic="$2"; local newest_proj="$3"; local newest_last="$4"
    printf '💡 %s handoff(s). Latest: %s (%s, %s). Type `/pickup` to see the list, or `/pickup N` to load row N.\n' \
        "$count" "$newest_topic" "$newest_proj" "$newest_last"
}

emit_mapping_block() {
    local mapping_records="$1"
    cat <<EOF
[resume-candidate-mapping]
${mapping_records}[/pickup-candidate-mapping]
EOF
}

# Shared helper: scan + sort + take top 8. Echoes the TSV records.
top_candidates() {
    local raw; raw=$(collect_candidates) || true
    [[ -z "$raw" ]] && return 0
    # Sort: primary by last_session date desc, tie-break by mtime epoch desc
    # so today's handoffs are ordered by actual recency, not undefined order.
    # Per-key reverse modifiers (`r`, `nr`) — global -r leaks across keys and
    # silently flipped the mtime tie-break to ascending in the previous form.
    printf '%s\n' "$raw" | sort -t$'\t' -k1,1r -k7,7nr | head -8
}

# SessionStart hook mode: emit 1 short line so the AI knows handoffs exist
# and builder can summon the full list with /pickup. No mapping, no instructions —
# the mapping is loaded only when /pickup is actually invoked.
real_scan_and_render() {
    local top; top=$(top_candidates)
    if [[ -z "$top" ]]; then
        # No active handoffs → silent (clean session, nothing to hint about)
        return 0
    fi
    local count; count=$(printf '%s\n' "$top" | grep -c .)
    local first_row; first_row=$(printf '%s\n' "$top" | head -1)
    local newest_last newest_topic newest_proj newest_mtime
    IFS=$'\t' read -r newest_last newest_topic newest_proj _ _ _ newest_mtime <<<"$first_row"
    local newest_human; newest_human=$(humanize_date "$newest_last" "$newest_mtime")
    # Truncate the latest topic to keep the hint line readable.
    local newest_topic_short
    newest_topic_short=$(printf '%s\t60\n' "$newest_topic" | pad_visual_batch | sed 's/[[:space:]]*$//')
    emit_session_hint "$count" "$newest_topic_short" "$newest_proj" "$newest_human"
}

# /pickup skill invocation (or `--list`) renders the boxed table.
list_full_table() {
    local top; top=$(top_candidates)
    [[ -z "$top" ]] && { echo "(no handoffs — clean session)"; return 0; }
    render_table "$top"
}

# `--mapping` mode: emit only the machine-readable mapping block.
# The /pickup skill calls this to resolve "1" / "launch" → handoff path.
list_mapping() {
    local top; top=$(top_candidates)
    [[ -z "$top" ]] && { echo "(no handoffs)"; return 0; }
    local mapping_records=""
    local idx=0
    while IFS=$'\t' read -r m_last m_topic m_project _m_schema m_path _m_branch _m_mtime; do
        [[ -z "$m_last" ]] && continue
        idx=$((idx + 1))
        mapping_records+="${idx}.path=${m_path}"$'\n'
        mapping_records+="${idx}.topic=${m_topic}"$'\n'
        mapping_records+="${idx}.project=${m_project}"$'\n'
    done <<<"$top"
    emit_mapping_block "$mapping_records"
}

main() {
    case "${1:-}" in
        --help|-h)  usage ;;
        --dry-run)  dry_run_fixture ;;
        --list)     list_full_table ;;
        --mapping)  list_mapping ;;
        "")         real_scan_and_render ;;
        *)
            echo "session-resume-prompt: unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
}

main "$@"
