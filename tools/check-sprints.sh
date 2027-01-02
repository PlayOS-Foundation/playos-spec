#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Shape check for sprint documents.
#
# Sprint docs are executable work packages: an agent should be able to start from one with no
# human handover. This checks the parts that can be checked mechanically. It is deliberately
# lenient about prose and strict about structure.
#
#   tools/check-sprints.sh          check src/sprints/Sprint-*.md
#   tools/check-sprints.sh --list   print the parsed task grid for every sprint
#
# Exit: 0 clean (warnings allowed), 1 on a hard failure.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

sprints_dir=${SPRINTS_DIR:-src/sprints}
fail=0
warn=0
err() { printf 'FAIL  %s\n' "$*"; fail=$((fail + 1)); }
wrn() { printf 'warn  %s\n' "$*"; warn=$((warn + 1)); }

# Sections every sprint has had since Sprint 0 — a missing one means a broken document.
required_major=("Required Repository Changes" "Agent Task Breakdown" "Acceptance Criteria")
# Sections added to the shape after Sprint 20. Old sprints predate them; new ones must not.
agent_sections=("Handover for a new agent" "Test Strategy" "Risks")

mapfile -t files < <(ls "$sprints_dir"/Sprint-*.md 2>/dev/null | sort -V)
[ "${#files[@]}" -gt 0 ] || { echo "no sprint documents found in $sprints_dir"; exit 1; }

if [ "${1:-}" = "--list" ]; then
    for f in "${files[@]}"; do
        printf '%s: ' "$(basename "$f" .md)"
        grep -oE '^\| S[0-9]+(\.[0-9]+)?-T[0-9]+ ' "$f" | tr -d '| ' | tr '\n' ' '
        printf '\n'
    done
    exit 0
fi

for f in "${files[@]}"; do
    base=$(basename "$f" .md)
    num=${base#Sprint-}                     # 27, 13.6, 11.5 …
    for sec in "${required_major[@]}"; do
        grep -qE "^## .*${sec}" "$f" || err "$base: missing '## ${sec}'"
    done

    # Task IDs must belong to this sprint and be unique.
    ids=$(grep -oE '^\| S[0-9]+(\.[0-9]+)?-T[0-9]+' "$f" | sed 's/^| //' | sort -V)
    if [ -z "$ids" ]; then
        err "$base: no task ID rows (expected '| S${num}-T1 | … |')"
    else
        bad=$(printf '%s\n' "$ids" | grep -v "^S${num}-T" || true)
        [ -z "$bad" ] || err "$base: task IDs from another sprint: $(echo "$bad" | tr '\n' ' ')"
        dupes=$(printf '%s\n' "$ids" | uniq -d)
        [ -z "$dupes" ] || err "$base: duplicate task IDs: $(echo "$dupes" | tr '\n' ' ')"
    fi

    # Status drives the rest: a sprint an agent will start cold must carry the handover layer.
    # Finished or assessment-only sprints are not retrofitted — that would be busywork.
    status=$(grep -m1 -i '^\*\*Status' "$f")
    major=${num%%.*}
    if [ -z "$status" ] && [ "${major:-0}" -ge 20 ] 2>/dev/null; then
        wrn "$base: no '**Status:**' line"
    fi
    cold=0
    if printf '%s' "$status" | grep -qi 'specified' && printf '%s' "$status" | grep -qi 'not started'; then
        cold=1
    fi

    if [ "$cold" -eq 1 ]; then
        for sec in "${agent_sections[@]}"; do
            grep -qE "^## .*${sec}" "$f" \
                || err "$base: specified but missing '## ${sec}' (an agent starts this cold)"
        done
        grep -q "Paste-ready agent prompt" "$f" || wrn "$base: no paste-ready agent prompt"
        grep -q "^### Gotchas that will cost hours" "$f" || wrn "$base: no 'Gotchas that will cost hours'"
        last=$(printf '%s\n' "$ids" | tail -1)
        grep -iE "^\| ${last} \|.*(close-out|result write-up)" "$f" >/dev/null \
            || wrn "$base: last task ($last) does not look like a close-out"
    fi

    # Registration: a sprint that is not in SUMMARY/roadmap is invisible to readers.
    grep -q "sprints/${base}.md" src/SUMMARY.md 2>/dev/null || wrn "$base: not linked from src/SUMMARY.md"
    grep -q "(${base}.md)" "$sprints_dir/roadmap.md" 2>/dev/null || wrn "$base: not linked from sprints/roadmap.md"
done

echo
printf '%d sprint document(s): %d failure(s), %d warning(s)\n' "${#files[@]}" "$fail" "$warn"
[ "$fail" -eq 0 ] || exit 1
