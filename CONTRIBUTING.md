# Contributing to playos-spec

Thanks for contributing to the PlayOS specification.

## Before Making Changes

1. Read [`src/architecture.md`](src/architecture.md) — it is the ground truth.
2. Check existing [ADRs](src/adr/) for relevant decisions.
3. File an issue for API changes before editing.

## Adding Documents

1. Create the file in the appropriate `src/` subdirectory.
2. Add it to `src/SUMMARY.md` in the correct position.
3. Link to it from at least one existing document.
4. Run `mdbook build` to verify no broken links.

## Adding ADRs

1. Copy format from an existing ADR.
2. Number sequentially: `ADR-NNNN-short-title.md`.
3. Status: `Proposed` | `Accepted` | `Superseded by ADR-XXXX` | `Deprecated`.
4. Add to `src/SUMMARY.md`.

## Adding Sprints

1. Copy [`src/sprints/_TEMPLATE.md`](src/sprints/_TEMPLATE.md) to `src/sprints/Sprint-NN.md` and fill it in.
2. Add the sprint to `src/sprints/roadmap.md` — the Sprint Plan table **and** the Implementation Order lanes.
3. Add it to `src/SUMMARY.md` under Delivery.
4. Run `tools/check-sprints.sh` and `mdbook build`.

The checker enforces the parts that can be checked mechanically: the three universal sections
(`Required Repository Changes`, `Agent Task Breakdown`, `Acceptance Criteria`), task IDs of the
form `SNN-Tk` that belong to their own sprint and are unique, a close-out task, and
registration in `SUMMARY.md` and `roadmap.md`.

A sprint whose status is `Specified … not started` must also carry the **agent handover
layer** — `Handover for a new agent`, `Gotchas that will cost hours`, `Test Strategy`, `Risks` —
because an agent will start it cold with no human handover. Finished and assessment-only
sprints are not retrofitted.

## Rules

- ADRs are append-only — supersede, never delete.
- Do not commit `book/` — it is in `.gitignore`.
- Do not add implementation code — this is a documentation repository.
- All code blocks must specify the language.

See [`AGENTS.md`](AGENTS.md) for AI agent conventions.

## Licensing and contribution terms

Documentation/specification prose is licensed **CC BY 4.0** (`LICENSE`); JSON
schemas, device profiles/fixtures and scripts are **MIT** (`LICENSE-CODE`).
By contributing you certify the Developer Certificate of Origin with a
`Signed-off-by` line (`git commit -s`). New script/schema/config files must
include an `SPDX-License-Identifier: MIT` header; docs prose needs no header.
Run `tools/check-license.sh` before opening a PR.

