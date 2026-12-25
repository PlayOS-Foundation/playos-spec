# Sprint 86 — Device Profile Contract and Schema

**Goal:** Turn the three device profiles in `playos-reference-devices` into a normative,
versioned and machine-validated contract: define capability identifiers, input action names,
display-default precedence, profile/probe merge semantics and failure/fallback rules in
`playos-spec`, publish the v1 JSON schema, and make every shipped profile validate in CI.

**Primary outcome:** `playos-spec/src/device-profiles.md` and
`playos-spec/schemas/device-profile-v1.json` exist; `rog-ally`, `generic-desktop` and
`asus-ultrabook` profiles carry `schema_version = 1` and validate with the reference-devices
validation tool; the "schema pending" notes are removed.

**Status:** ✅ Done (2026-12-25) — contract, schema, validated profiles and CI shipped.

**Sequencing:** First sprint in the device-profile lane; gates Sprints 87–89. Touches
`playos-spec`, `playos-reference-devices` and `playos-memorymap` (close-out only). No runtime,
image or consumer code changes.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-reference-devices playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-reference-devices/AGENTS.md`, `playos-reference-devices/gen-context.md`,
`playos-reference-devices/README.md`, all three `device-profile.toml` files, the existing
schemas under `playos-spec/schemas/`, `playos-memorymap/MODULES/device-profiles.md`, and
the [Sprint 86](Sprint-86.md) design below.

### State of the world (condensed — still authoritative)

- Profiles live at `playos-reference-devices/rog-ally/device-profile.toml`,
  `generic-desktop/device-profile.toml` and `asus-ultrabook/device-profile.toml`; all use
  `[device]`, `[input]`, `[display]`, `[capabilities]` and cite RFC-0006.
- The profiles are **metadata only today**: no runtime or image-build component reads them.
  Runtime hardware capability probing and per-target Buildroot defconfigs remain the
  behavior actually shipped.
- `playos-spec/schemas/` currently contains only `catalog-v1.json`,
  `game-manifest-v1.json`, `gpk-header-v1.json`; `device-profile-v1.json` is missing.
- `playos-memorymap/MODULES/device-profiles.md` records the target design and sprint path
  (S86→S89).
- ROG Ally is hardware-validated; generic desktop/QEMU is the CI target; ASUS Ultrabook is
  a profile-only reference until physical bring-up.

### Gotchas that will cost hours

- **Spec repo rules:** update `src/SUMMARY.md` when adding a document, add the doc to the
  relevant section, never commit `book/`, and run `tools/check-sprints.sh`.
- **Reference-devices rules:** profiles are TOML authoring metadata; do not add Alpine or
  image-build instructions to this repo, and do not claim runtime wiring yet.
- **Do not over-model:** v1 must cover what is needed for input actions, display defaults and
  capability gates now; optional future sections must not block unknown-key rejection at
  build time. Runtime tolerance is an S88 concern.
- **JSON schema vocabulary:** keep the schema strict and deterministic. Define whether a key
  is required, nullable, enum or boolean in one place; do not let examples drift from it.
- **Numbers and paths:** keep `schema_version`, profile ids and capability/action ids stable;
  they become a cross-repo contract in S87–S89.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 86 — Device Profile Contract and Schema.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-86.md, then
playos-reference-devices/AGENTS.md, gen-context.md, README.md, all three device-profile.toml
files, playos-spec/schemas/, and playos-memorymap/MODULES/device-profiles.md.

WORK ISOLATED: implement the normative spec doc + schema + profile normalization + validation
tooling in playos-spec and playos-reference-devices. The close-out task S86-T4 is
coordinator-owned — do NOT do it. Do not add runtime/image code.

DELIVERABLE: a versioned device-profile contract (capability ids, input action names, display
defaults, merge/fallback rules), schemas/device-profile-v1.json, schema_version = 1 in all
three profiles, a validation script and CI check, and docs that no longer say the schema is
pending. Commit per task; run tools/check-sprints.sh and mdbook build before finishing.
```

---

## Decisions locked

1. **Canonical authoring format:** TOML `device-profile.toml` remains the source in
   `playos-reference-devices`; every profile starts with `schema_version = 1`.
2. **Normative spec:** `playos-spec/src/device-profiles.md` defines identifiers, semantics,
   merge/precedence, fallback and compatibility; `playos-spec/schemas/device-profile-v1.json`
   is the machine contract.
3. **Capability ids are stable strings** (e.g. `input.basic`, `input.touch`,
   `input.keyboard`, `input.touchpad`, `input.mouse`, `display.info`, `display.brightness`,
   `power.battery`, `system.overlay`, plus the ROG Ally 7.4 hardware ids
   `power.firmware_profile`, `power.suspend_s0i3`, `power.battery_limit`, `power.tdp`,
   `display.panel_overdrive`, `wireless.bluetooth`), declared as booleans under
   `[capabilities]`.
4. **Input actions are stable logical names** (`home_button`, `quick_settings_button`,
   gamepad/keyboard/touchpad/mouse nodes, D-pad and face-button aliases); physical evdev/HID
   aliases and per-device quirks are data, not duplicated C constants.
5. **Precedence:** profile declares supported/expected policy; runtime probe declares actual
   presence. Effective capability = profile-supported AND probe-present. EDID/probed display
   facts win over profile display defaults.
6. **Validation is fail-fast at build time:** unknown keys, duplicate ids, invalid enum values
   and unsupported schema versions fail validation; runtime fallback is specified for S88.
7. **No runtime consumption in this sprint:** no `playos-init`, `playos-shell`,
   `playos-compositor`, `playos-platform-api` or `playos-refdistro` edits.

---

## Design

### Normative contract (`playos-spec/src/device-profiles.md`)

Document:

- artifact identity (`[device]` id, name, target type) and `schema_version`;
- `[input]` mapping/aliases for home, quick-settings, volume keys, controller, keyboard,
  touchpad, mouse, D-pad and face buttons;
- `[display]` default width/height/refresh-rate with EDID precedence;
- `[capabilities]` allowed ids and their meaning, including the optional ROG Ally 7.4
  hardware ids (`power.firmware_profile`, `power.suspend_s0i3`, `power.battery_limit`,
  `power.tdp`, `display.panel_overdrive`, `wireless.bluetooth`) that S96–S100 declare and
  S98/S99 gate on;
- compatibility rules: v1 rejects unknown keys at build time; additive fields require a
  schema-version decision;
- runtime merge/fallback rules that S87–S89 will implement (profile-supported + probe-present;
  missing/invalid profile falls back to built-in generic profile with a warning);
- a short porting checklist for adding a device.

### Schema

`playos-spec/schemas/device-profile-v1.json` should describe the TOML-to-JSON normalized shape
used by S87's exporter: top-level `schema_version`, `device`, `input`, `display`,
`capabilities`, with enums for capability ids, target types and input fields. Keep the
reference-devices validation tool report actionable file/field errors.

### Reference profile normalization

Update the three TOML files to add `schema_version = 1`; align optional fields
(`keyboard`, `mouse`, `touchpad`, `builtin_controls`, button/axis names) with the schema; keep
the existing hardware notes and status honestly marked metadata-only. Add a
`tools/validate-device-profiles.sh` (or Python equivalent) to `playos-reference-devices` and
wire it into that repo's CI; document it in README/AGENTS/gen-context/ROADMAP.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | Add `src/device-profiles.md`, `schemas/device-profile-v1.json`; register the doc in `SUMMARY.md`; add this sprint and roadmap/queue entries. |
| `playos-reference-devices` | Add `schema_version = 1` and schema-aligned fields to all three profiles; add validation tool/fixtures/CI; update README/AGENTS/gen-context/ROADMAP to remove "schema pending". |
| `playos-memorymap` | Close-out: link/update the device-profiles feature page and STATUS queue only. |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S86-T1 | Write normative `src/device-profiles.md` and `schemas/device-profile-v1.json`; register doc in `SUMMARY.md`; define capability/action ids, merge and fallback rules | `playos-spec` | done |
| S86-T2 | Normalize the three `device-profile.toml` files to `schema_version = 1` and schema-aligned input/display/capability fields | `playos-reference-devices` | done |
| S86-T3 | Add profile validation tool + valid/invalid fixtures + CI wiring; update reference-devices README/AGENTS/gen-context/ROADMAP | `playos-reference-devices` | done |
| S86-T4 | Close-out: sprint Result, roadmap status, STATUS/feature page pointers, spec pin and verification evidence | `playos-spec`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `playos-spec/src/device-profiles.md` and `playos-spec/schemas/device-profile-v1.json` exist
   and are linked from `src/SUMMARY.md`; `mdbook build` passes.
2. All three profiles have `schema_version = 1` and validate with the reference-devices
   validation command; invalid fixtures fail with clear errors.
3. Validation runs in reference-devices CI (or a documented workflow check) and passes.
4. Reference-devices README/AGENTS/gen-context/ROADMAP no longer claim the schema is pending;
   they point to the spec contract and explicitly state runtime/build wiring is S87–S89.
5. `tools/check-sprints.sh` reports 0 failures/0 warnings and no new failures/warnings for
   S86; Result section records commands and evidence.

---

## Test Strategy

- **Host / static:** schema validation tool against all profiles and invalid fixtures; `bash
  tools/check-sprints.sh`; `mdbook build`; `git diff --check`.
- **QEMU:** none.
- **On device (ROG Ally):** none; no runtime behavior changes in this sprint.

---

## Risks

| Risk | Mitigation |
|---|---|
| Contract is over-engineered before a consumer needs it | Keep v1 to input actions, display defaults and capability ids; defer hardware hints to a later version |
| TOML/schema drift between docs and validator | One validation tool used by CI; fixtures cover every section; README links the schema |
| Accidentally claiming runtime support | Explicit status language in spec/reference docs and acceptance criterion 4 |
| Breaking existing profile consumers/docs | Keep existing keys compatible; add schema_version and document any renamed field in Result |

---

## Result (2026-12-25)

**Closed:** 2026-12-25 on `playos-spec` (this commit, `src/device-profiles.md` + `schemas/device-profile-v1.json`), `playos-reference-devices` (profiles normalized, validator + fixtures + CI, docs).

- Contract: `playos-spec/src/device-profiles.md` defines artifact identity/schema version, logical input aliases, display-default/EDID precedence, capability ids (including ROG Ally 7.4 ids for S96–S100), effective-capability/fallback rules and the strict v1 compatibility rules; registered in `SUMMARY.md`.
- Schema: `playos-spec/schemas/device-profile-v1.json` (draft-07, `additionalProperties: false`, capability enum properties, input alias pattern, display bounds, targetType enum).
- Reference profiles: all three TOMLs carry `schema_version = 1`; pending-schema wording removed from README/AGENTS/gen-context/ROADMAP/rog-ally README; runtime/build wiring explicitly marked S87–S89.
- Validation: `python3 tools/validate-device-profiles.py` → 3/3 profiles valid; `--self-test` → 2 valid fixtures accepted, 6 invalid fixtures rejected; workflow `.github/workflows/device-profiles.yml` checks out playos-spec for the schema and runs both commands.
- Decisions carried to S87–S89: strict v1 rejects unknown keys at build time; runtime tolerance/fallback (missing/invalid profile → generic profile + warning) is implemented in S88; profile-supported AND probe-present for effective capabilities; profile does not claim unimplemented ROG Ally 7.4 capabilities yet (S96–S100 declare them).
