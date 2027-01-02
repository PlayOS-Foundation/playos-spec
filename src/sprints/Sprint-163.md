# Sprint 163 — Security and Release Operations Maturity

**Goal:** Move PlayOS from development security defaults to production-grade release operations: a manifest-signature enforcement policy (dev warn, production enforce), production signing-key separation and Secure Boot ceremony runbook, SBOM/dependency/vulnerability gates, automated backup/restore and offsite rehearsal, expanded security-audit CI, and closure or explicit tracking of the operator-gated checks.

**Primary outcome:** Icons/logic and docs define a dev-vs-production manifest-signature policy with enforcement tested behind a build/profile switch; an SBOM and vulnerability/license scan runs in CI and covers image/C/Go/Python dependencies; backup/restore (Postgres, volumes, store key) is scripted and rehearsed locally, with offsite restic configuration validated; security-audit static checks cover the new invariants; production signing key roles and a Secure Boot/key ceremony runbook exist with test-key verification and operator checklists.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready. Mixed gate: code, tests, SBOM and audit checks can land without operator input; production key ceremony/Secure Boot enrollment, real SMTP/TOTP/offsite credentials remain **operator-gated**. Touches `playos-init`, `playos-refdistro`, `playos-cloud` (identity/ops scripts), `playos-spec` (`security-model.md`, ADRs), `playos-memorymap`. No new public API.

**Sequencing:** Phase 2 of Lane V; depends on S154 (licensing baseline, done), S120 hardening, S118/S133/S149/S150/S154 cloud/store state and S162 diagnostics/audit targets. Can start code tasks in parallel with Phase 1; operator-gated items are tracked and recorded.
---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-cloud playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: `playos-spec/src/security-model.md`, `Sprint-12.md`, `Sprint-120.md`, `Sprint-154.md`, `Sprint-118/133/149/150.md`, `src/sprints/roadmap.md`; `playos-init/src/supervisor.c` (manifest signature warn-only ~line 2896), `src/security/{manifest_verify.c,game_key.h}`; `playos-refdistro/scripts/{security-audit.sh,create-update-bundle.sh,sign-update-manifest.sh,sign-manifest.sh,embed-update-key.sh,gen-update-key.sh}` and `.github/workflows/{production-build.yml,release.yml,dev-release.yml,license.yml}`; `playos-cloud/identity/scripts/{security-audit.sh,backup-postgres.sh,restore-drill.sh,check-secrets.sh,check-drift.sh,test-public-config.sh}`; `playos-memorymap/STATUS.md` §Parked checks.

### State of the world (condensed — still authoritative)

- **Manifest signatures are warn-only today:** `playos-init/src/supervisor.c` logs `manifest signature verified` or `WARN: game manifest signature INVALID/unverifiable` and never blocks; `src/security/manifest_verify.c` + `game_key.h` implement Ed25519 verification with an embedded key; dev keys only (`playos-refdistro/keys/dev/`); production keys are post-MVP.
- **VPS/cloud ops exist:** hardened Compose/Caddy, `security-audit.sh` (static CI mode), `backup-postgres.sh`, `restore-drill.sh`, restic encrypted backups support, `check-secrets.sh`, `check-drift.sh`; `PLAYOS_BACKUP_OFFSITE_REPOSITORY` unset; SMTP/TOTP operator checks open (STATUS parked #24); `production-build.yml` asserts no debug artifacts.
- **No SBOM/vulnerability/license-dependency gate:** S154 added LICENSE/NOTICE/SPDX and `license.yml`/`check-license.sh`; there is no generated SBOM, dependency vulnerability scan or image package inventory in CI.
- **Secure Boot / production signing:** EFI/update signing use dev-signed bundles/keys (`sign-efi.sh`, `sign-update-manifest.sh`, `embed-update-key.sh`); production Secure Boot key ceremony is post-MVP; documentation lives in `security-model.md`/`docs/security-hardening.md`.

### Gotchas that will cost hours

- **Never commit production keys or secrets; never print secret values in scripts/tests;** dev keys only under `playos-refdistro/keys/dev/`; operator ceremony steps stay documented and gated.
- **Manifest enforcement can brick owned/dev games:** production enforcement needs an explicit allowlist/dev-key policy and clear failure behavior (refuse launch with user-visible reason) — don't silently break existing dev-signed games; test both dev and prod profiles.
- **Restore drills must use throwaway volumes/DBs** and must not touch live VPS state without authorization; scripts must validate hashes/ownership (65532 volume, store-key 600).
- **SBOM/license outputs must respect S154 license map** (MIT code, AGPL servers, CC BY docs, third-party notices); don't invent a conflicting license policy.
- **Operator-gated items stay parked unless actually performed:** SMTP/TOTP/offsite keys/Secure Boot enrollment require credentials/ceremony; record them as parked, not done.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 163 — Security and Release Operations Maturity.

START HERE: read playos-spec/src/sprints/Sprint-163.md, security-model.md, S120/S154, then the init manifest verification, refdistro signing/audit/workflows and cloud ops scripts.

WORK ISOLATED: implement in playos-init, playos-refdistro and playos-cloud; close-out S163-T6 is coordinator-owned — do NOT do it. Commit per task.

DELIVERABLE: dev/prod manifest-signature policy + tested enforcement switch, SBOM/dependency/vuln/license CI gate, scripted backup/restore + offsite rehearsal harness, production key roles/Secure Boot ceremony runbook (test-key verification + operator checklist), expanded security-audit checks/CI, docs/Result.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-init status -sb && git -C playos-refdistro status -sb && git -C playos-cloud status -sb, then read supervisor manifest verification, signing/audit scripts and hardening docs.
```
---

## Decisions locked

1. **Two-tier signature policy:** dev/test builds keep warn-only logging (with clear structured fields); production profile enforces signatures for packages/manifests per `security-model.md`, with an explicit allowlist/key-rotation mechanism and deterministic refusal reason. Enforcement is gated by build profile and tested on both.
2. **SBOM format:** generate SPDX 2.3 or CycloneDX JSON for the image (Buildroot package/license info + vendored components) and Python/Go dependency SBOMs; store as CI artifacts and fail on new high/critical-known CVEs or license violations per documented policy.
3. **Backups are code + rehearsal:** every backup/restore/offsite path must have a runnable script/test using throwaway state; live VPS credentials remain operator-gated.
4. **Production key ceremony is documented and script-verifiable with test keys:** key roles (EFI/update/store/game manifest), separation, storage, rotation, revocation and Secure Boot enrollment steps live in spec/docs with a runbook; tests prove scripts reject wrong keys/permissions.
5. **Operator checks tracked explicitly:** SMTP/TOTP/offsite/Secure Boot items remain a checklist in STATUS/Result with owner/gate; no fake completion.

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-init` | Manifest signature enforcement switch/policy + structured logs + refusal path/tests; security audit invariants. |
| `playos-refdistro` | Signing key role docs/scripts/testing; SBOM generation script + workflow; vulnerability/license dependency gate; extended `security-audit.sh`; backup/restore rehearsal hooks; workflow updates. |
| `playos-cloud` | Identity ops: backup/restore/offsite rehearsal harness improvements, `security-audit.sh --static` extensions, operator checklist docs; no secret changes unless operator-gated. |
| `playos-spec` | `security-model.md` manifest policy/SBOM/backup/key-ceremony updates (ADR if policy changes), Sprint 163 Result. |
| `playos-memorymap` | STATUS parked/operator checks + pins. |

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S163-T1 | Manifest signature enforcement policy: build/profile-gated dev-warn vs production-enforce, allowlist/rotation mechanics, refusal UX/log, tests | `playos-init` | not started |
| S163-T2 | SBOM + dependency/license/vulnerability gate: image and language SBOM generation script + CI workflow + policy thresholds | `playos-refdistro` | not started |
| S163-T3 | Backup/restore and offsite rehearsal automation: throwaway round-trip tests for Postgres/volumes/store key, restic offsite config validation/runbook, `restore-drill.sh` automation | `playos-cloud, playos-refdistro` | not started |
| S163-T4 | Production signing key roles + Secure Boot/key ceremony runbook: dev/prod key separation, permissions checks, test-key end-to-end signing verification, operator checklist (gated) | `playos-refdistro, playos-spec` | not started |
| S163-T5 | Extend `security-audit.sh` (static) checks + CI wiring for new invariants (signature policy, SBOM gate, backup/restore script presence, hardening tweaks) | `playos-cloud, playos-refdistro` | not started |
| S163-T6 | Close-out: result write-up, pins, roadmap/STATUS updates (operator-gated items tracked) | `playos-spec, playos-memorymap` | not started |

## Acceptance Criteria (exit)

1. Dev and production profiles both have tested manifest-signature behavior: production refuses invalid/unverifiable signatures with a deterministic log/reason, dev warns; tests cover allowlist/rotation and do not break existing dev-signed fixtures by default.
2. CI generates a valid SBOM artifact for the image and dependency sets, runs vulnerability/license checks with documented thresholds, and fails on a seeded violation; no secrets printed.
3. Backup/restore rehearsal runs from scratch in a disposable environment and validates Postgres/volume/store-key consistency; offsite restic configuration check/runbook exists; live actions remain operator-gated.
4. Production signing-key roles and Secure Boot ceremony runbook are documented and script-verified with test keys; wrong-key/permission failures are rejected; operator checklist recorded.
5. `security-audit.sh --static` passes (0 failures) with new checks in CI; docs/spec/STATUS/Result updated; no production secrets committed.

## Test Strategy

- **Host/CI:** Go/C unit tests for signature enforcement; SBOM generator tests; workflow/script dry-runs; `security-audit.sh --static`; `check-secrets.sh`; license checks (S154) stay green.
- **Local stack/throwaway:** backup→restore drill (`restore-drill.sh`) in disposable Postgres/volume; offsite restic dry-run/config validation.
- **Device/QEMU:** manifest enforcement test with dev fixtures (warn) and production-mode profile test (enforce); no hardware requirement beyond QEMU.

## Risks
| Risk | Mitigation |
|---|---|
| Production enforcement breaks existing games | Default dev builds warn; production enforcement supports allowlist/key rotation and clear refusal; tests cover both profiles |
| SBOM/vuln scanning noisy | Start with documented thresholds and artifact-first workflow; report summary with explicit failure policy for high/critical |
| Backup scripts accidentally touch live data | Require explicit env/target and refuse non-disposable paths by default; restic/offsite operator-gated |
| Key ceremony docs drift from scripts | Test-key verification + CI checks; runbook owned in spec/docs; STATUS checklist |

## Result

Not yet — filled at close-out.
