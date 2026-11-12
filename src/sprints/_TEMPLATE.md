# Sprint NN — <title: what the system gains>

<!--
TEMPLATE. Copy to `Sprint-<NN>.md`, fill every section, then delete this comment block
and any section you genuinely do not need (keep the three marked REQUIRED).

Register the new sprint in two places or it does not exist:
  1. `src/SUMMARY.md` (Delivery section, in numeric order)
  2. `src/sprints/roadmap.md` (Sprint Plan table + the Implementation Order lanes)
Then run: `tools/check-sprints.sh` and `mdbook build`.

Style (from `CONTRIBUTING.md`): present tense, imperative headings, language-tagged code
blocks, relative `[links](Sprint-NN.md)`. British/American mixed is fine; be consistent per doc.
-->

**Goal:** one paragraph — the outcome, not the activity. If this paragraph could describe
three different sprints, it is too vague.

**Primary outcome:** the single sentence that closes the sprint. It must be observable.

**Status:** 🟡 Specified (YYYY-MM-DD) — implementation not started.
<!-- Later: 🟢 In progress (T1..T3 landed) · ✅ Done (verified on device YYYY-MM-DD) · ⛔ Blocked (on what) -->

**Sequencing:** what must land before this, what this gates, and whether it is parallel-safe
with other in-flight sprints. Name the repositories it touches so a coordinator can see the
collision risk.

---

## Handover for a new agent — start here

<!-- REQUIRED for anything specified after Sprint 20. This section is why an agent can start
without a human in the loop. If you cannot write it, the sprint is not specified yet. -->

### First action (mandatory)

```sh
cd ~/playos && for d in <repos this sprint touches>; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: [the contract doc this implements], this sprint, `<repo>/AGENTS.md`
for every repo you will touch, and [the consumer or predecessor sprint].

### State of the world (condensed — still authoritative)

<!-- What is already true in the code today that the agent would otherwise assume wrongly.
Numbers, paths, commits. Rewrite this at each handover; do not let it rot. -->

### Gotchas that will cost hours

<!-- Traps already paid for by someone else. Link the `G-###` entry in
`playos-memorymap/08-gotchas.md` when one exists, rather than retelling it. -->

- …

---

## Paste-ready agent prompt

<!-- REQUIRED if an agent will be launched cold on this sprint. Keep it self-contained:
the prompt is pasted with no other context. -->

```text
You are implementing Sprint NN — <title>.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-NN.md — the complete,
agent-ready spec. Also read <contract doc>, <repo>/AGENTS.md, and <consumer sprint>.

WORK ISOLATED: implement only in <repo>. Every other repository is read-only reference.
The close-out task SNN-T<n> is coordinator-owned — do NOT do it.

DELIVERABLE: <the acceptance criteria, compressed into one paragraph — observable outcomes,
not activities>.

FIRST ACTIONS: cd /home/nikmes/playos && git -C <repo> status -sb && git -C <repo> log --oneline -3,
then read <the files that define the contract>. Commit per task. Run the <checks> before finishing.
```

---

## Decisions locked

<!-- Numbered. If a decision here is wrong, it is superseded by an ADR — not edited in place
mid-sprint. Link the ADR when one exists (`[ADR-00NN](../adr/ADR-00NN-....md)`). -->

1. **<Decision>** — the constraint it imposes on the implementer.
2. …

---

## Design

<!-- Optional for small sprints. Use it for layouts, protocols, state machines, schemas.
Delete the whole section rather than leaving it empty. -->

### <Aspect>

---

## Required Repository Changes

<!-- REQUIRED. Every repo the sprint writes to, with the work in one line each.
"No platform repos change" is a useful sentence — say it explicitly. -->

| Repo | Work |
|---|---|
| `playos-….` | … |

---

## Agent Task Breakdown

<!-- REQUIRED. IDs are `S<NN>-T<k>`. One row per commit-sized unit; the last row is always
close-out (result write-up, pins, roadmap status). Status values: `not started`, `in progress`,
`done`, `parked (why)`. -->

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| SNN-T1 | … | `playos-….` | not started |
| SNN-Tn | Close-out: result write-up, pins, roadmap status | `playos-spec`, `playos-refdistro` | not started |

---

## Acceptance Criteria (exit)

<!-- REQUIRED. Numbered, demonstrable, and falsifiable. "Works on the Ally" is not a criterion;
"boots to the shell in under 5 s on the Ally, hash-matched to commit <sha>" is.
Name the evidence artifact per criterion where you can. -->

1. …
2. Spec result section filled; `SUMMARY.md`/roadmap updated; pins bumped.

---

## Test Strategy

<!-- Which of the seven layers in `src/testing.md` apply, and what each one proves.
Say explicitly which criteria stay unverified without hardware. -->

- **Host (`ctest`):** …
- **QEMU:** …
- **On device (ROG Ally):** … — or: none; hardware acceptance is not claimed.

---

## Risks

| Risk | Mitigation |
|---|---|
| … | … |

---

## Result

<!-- Filled at close-out, never before. Leave the heading and delete the examples. -->

**Closed:** YYYY-MM-DD on <commit(s)>.

- What shipped, with the artifact that proves it (hash, log line, screenshot, CI run).
- What was parked and why (`playos-memorymap/STATUS.md` §Parked must carry it too).
- What this changed in the specs (contracts, ADRs, other sprints' gates).
