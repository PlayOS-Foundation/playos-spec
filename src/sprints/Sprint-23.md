# Sprint 23 — Internet Update Delivery (GitHub Releases)

**Goal:** Give the existing A/B update engine an internet path: discover a signed
manifest on GitHub Releases, download the `.playosb` over HTTPS, verify it, and hand it to
the existing apply flow — user-initiated, with the offline USB path untouched.

**Primary outcome:** on a network-connected Ally whose clock is valid, the Media Bar System
column → Check for Update reports the newest published version and size; the user confirms; the
download shows progress and resumes after an interruption; Apply Update writes the inactive
slot; Restart to Apply reboots into it; automatic rollback still works.

**Status:** 🟡 Reviewed implementation-ready (2026-12-06). **T1 amended**; T2–T12 pending.

**Prerequisites:** S11 (A/B engine), S12 (Ed25519 primitives + dev key pattern), S16
(`playos-net`), S31/S44/S45/S46 (network bundle delivery, raw/resume upload, farm, boot-chain
v2 with rootfs+boot payloads and the manager), **S47 (system time — this sprint consumes its
clock contract and never runs NTP itself)**, and the tag-driven release pipeline.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-spec playos-init playos-refdistro playos-shell playos-runtime; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Read: this doc, `Sprint-46.md` (bundle v2 + manager), `playos-init/src/update.c` (verifier),
`playos-init/src/security/ed25519.c` + `manifest_verify.c`, `playos-init/src/ipc_handler.c`
(`ApplyUpdate` ~948), `playos-runtime/src/trusted_control.c`,
`playos-shell/src/screen_system.c` (update actions), `scripts/create-update-bundle.sh`,
`scripts/sign-manifest.sh`, `.github/workflows/release.yml`, and the defconfigs.

### State of the world (verified 2026-12-06 — authoritative)

- **The bundle is now v2 with two payloads.** S46's `create-update-bundle.sh` emits
  `format:"playosb-2"` with `payloads:[rootfs,boot]` and a **hex HMAC-SHA256** signature
  (`sig_alg:"hmac-sha256-dev"`). init's verifier accepts `playosb-1` (rootfs only) and
  `playosb-2`, and requires `sig_alg == hmac-sha256-dev`. `make update-bundle` now passes
  `bzImage.install` when present.
- **`ApplyUpdate` is synchronous in the IPC handler** and blocks PID 1 for the whole write.
  `UpdateProgress` is emitted with `"stage":"verify"` (not `step`), and no download progress
  exists. There is one update at a time; a game blocks apply.
- **The shell update UI lives in `screen_system.c`**, not `screen_settings.c`:
  Check for Update only scans `/data/updates/*.playosb`; Apply calls
  `playos_trusted_apply_update()`; Restart to Apply only reboots after a separate apply.
- **Ed25519 exists but is game-only and warn-only.** `security/ed25519.c` and
  `manifest_verify.c` verify `manifest.json.sig` against `game_key.h`; failures only log.
  The dev seed is `keys/dev/manifest-key.sec`; there is **no update key**.
- **libcurl and CA certificates are not selected** in any defconfig. There is no HTTPS
  client in the image today.
- **The device clock is wrong after a fresh install.** On 2026-12-06 the Ally reported
  `Wed May 7 03:04:01 UTC 2025`. Time is **not this sprint's problem** — [Sprint 47](Sprint-47.md)
  owns the kernel RTC, the SNTP client and the `/run/playos/time/status` contract. This sprint
  requires a valid clock and reports why it has none; it must never sync time itself.
- **`release.yml` still builds a v1 bundle** (`create-update-bundle.sh` with three args), no
  boot payload, and publishes no update manifest.
- **No channel value is baked in.** `/etc/playos/build-info` has version/spec/shell/kernel,
  no `dev`/`prod` channel.
- GitHub's stable `releases/latest/download/<asset>` URL works only for **fixed asset
  names**; tag-named bundles are reachable through the tag URL in the manifest.

### Gotchas that will cost hours

- **Do not reuse the game manifest key for OS updates.** A compromised game-signing key
  must not be able to sign an OS image. Add a separate update key and public key.
- **Do not call this format "PBS2" or "v2".** v2 already exists (S46). The Ed25519 on-disk
  format is **`PBS3`/`playosb-3`** and must carry both payloads.
- **TLS without time is a false positive/negative factory.** Certificates have validity
  windows; a 2025 clock cannot validate a 2026 certificate. Ask S47 for a usable clock and
  fail with a specific reason; never disable verification in a product path and never add an
  NTP client here.
- **PID 1 must not block on curl.** Fork a fetch/download worker (or exec a helper) and
  stream progress over a pipe; supervision and input keep running.
- **Manifest canonicalisation is a trap.** Do not embed a `signature` field in JSON and
  hope every producer serialises identically. Publish a **detached**
  `playos-update.json.sig` over the exact bytes.
- **`releases/latest/download/playos-update.json` is only stable if the asset name never
  changes.** Keep `playos-update.json` and `playos-update.json.sig` fixed; version the
  bundle asset inside the manifest.
- **A resumed download may be a different object** if the URL is not version-pinned. Use the
  version-pinned bundle URL from the manifest and verify size+SHA at the end.
- **One verified bundle only.** A stale `.part` or a second bundle makes the apply state
  ambiguous; clean/refuse explicitly.
- **The production image has a shell but no debug tools.** The update path must work from
  the shell UI with no SSH/curl CLI; keep the helper packaged in both dev and prod.
- **Do not change the offline path.** USB-installed `.playosb` files must still be found and
  applied.

---

## Decisions locked (revised 2026-12-06)

1. **Format is `PBS3`/`playosb-3`.** Layout: `PBS3` magic, u32 header length, JSON header
   (`format:"playosb-3"`, `version`, `payloads:[rootfs,boot]`, `sig_alg:"ed25519"`), the
   concatenated payloads, u32 `sig_len` = 64, and a **raw 64-byte Ed25519 signature** over
   every preceding byte. v1/v2 remain readable for development; release/CI only publishes
   v3. The S46 payload order and rootfs/boot verification are reused.
2. **A dedicated update key.** `keys/dev/update-key.sec` (dev) with the public key embedded
   in init (`update_key.h`). The game manifest key is untouched. Production key management
   stays post-MVP.
3. **Manifest is signed detached.** Fixed asset names `playos-update.json` and
   `playos-update.json.sig`; the signature covers the exact manifest bytes.
4. **Network work runs outside PID 1.** A small `/usr/bin/playos-update-fetch` helper owns
   libcurl/TLS and writes bytes; init owns policy, verification, staging and apply. The
   helper is started only after the rootfs pivot (it lives in the squashfs), streams
   JSON progress on stdout, and is reaped by init. No libcurl in the initramfs PID 1.
5. **TLS with a clock S47 vouches for.** `ca-certificates` is packaged. Before any HTTPS
   request init asks the time contract (`TimeStatus`, [Sprint 47](Sprint-47.md)) whether the
   clock is usable, and requests a sync (`SyncClock`) if it is not. Three outcomes are kept
   distinct so the shell can say the right thing:

   | S47 state | This sprint's reason |
   |---|---|
   | no default route | `no_network` |
   | `synced`/`manual`/`rtc` with a plausible clock | proceed |
   | sync attempted, still implausible | `clock_invalid` |

   This sprint adds no NTP client, no server list and no clock persistence of its own.
   `http://` is accepted only when `/data/config/allow-http-update` exists (dev/local tests).
6. **Manual, user-initiated flow.** Check when the user asks; download only after confirm;
   no timers, no background checks, no auto-apply. Download while a game runs is allowed;
   Apply remains rejected while a game runs.
7. **One staged bundle.** `/data/updates/<version>.playosb` is written via `.part` + fsync +
   rename. A verified bundle makes Check report `staged`; a second download is refused
   (`bundle_staged`). Stale partials are removed on version change or failure.
8. **Newer-only.** A manifest is accepted only if its version is strictly greater than the
   active slot's version. Equal/older returns `up_to_date`; downgrade stays a recovery/USB
   operation.
9. **Channel is baked in.** `PLAYOS_CHANNEL=dev|prod` in `/etc/playos/build-info`; a
   manifest whose `channel` differs is rejected with `channel_mismatch`.
10. **UI semantics.** Check → shows available version/size; Confirm → download and stage;
    **Apply Update** writes the inactive slot (existing `ApplyUpdate`); **Restart to
    Apply** reboots. This matches today's split and keeps apply/reboot explicit.
11. **`UpdateProgress` uses `step`,** values `manifest`, `verify`, `download`, `apply`;
    the existing `"stage":"verify"` emit site is corrected.
12. **GitHub Releases is the first source.** The manifest URL defaults to
    `https://github.com/PlayOS-Foundation/playos-refdistro/releases/latest/download/playos-update.json`;
    `/data/config/update-url` overrides it (self-hosted later is config, not code).

---

## Design

### Bundle `playosb-3`

```
[4B "PBS3"][u32 header_len][JSON header][rootfs payload][boot payload]
[u32 sig_len=64][64B Ed25519 signature over all preceding bytes]
```

```json
{"format":"playosb-3","version":"0.4.0","sig_alg":"ed25519",
 "payloads":[{"kind":"rootfs","size":…,"sha256":"…"},
             {"kind":"boot","size":…,"sha256":"…"}]}
```

The signature is verified before any partition/ESP write. Payload SHA-256 checks remain
per-payload. `create-update-bundle.sh` gains a `--key` (dev default) and always emits v3 when
a boot payload is present; a rootfs-only v3 is not published.

### Manifest and signature

`playos-update.json` (exact bytes, no trailing whitespace churn):

```json
{"manifest_version":1,"channel":"dev","version":"0.4.0",
 "bundle_url":"https://github.com/PlayOS-Foundation/playos-refdistro/releases/download/v0.4.0/playos-v0.4.0-rog-ally-update.playosb",
 "bundle_size":138000000,"bundle_sha256":"…"}
```

`playos-update.json.sig` is the raw 64-byte Ed25519 signature over the manifest bytes.
Version strings are normalized by stripping a leading `v` and compared as
`MAJOR.MINOR.PATCH` (numeric; pre-release ordering is not needed in v1).

### Fetch helper (`/usr/bin/playos-update-fetch`)

```
playos-update-fetch check    --url URL --out-dir DIR
playos-update-fetch download --url URL --sha256 HEX --size N --dest PATH --part PATH
```

- `check` fetches `URL` and `URL.sig` with libcurl, writes them to `DIR`, prints
  `{"event":"fetched","manifest":"…","sig":"…"}`; non-2xx/too-large is an error.
- `download` streams to `.part` with `CURLOPT_RESUME_FROM` when the file exists, emits
  `{"event":"progress","percent":N}`, and on completion prints `{"event":"done"}`. The
  caller verifies size/SHA; the helper does not rename.
- Limits: manifest ≤ 256 KiB, bundle ≤ 512 MiB; timeouts 15 s connect / 300 s total;
  TLS verification on, CA bundle `/etc/ssl/certs/ca-certificates.crt`.
- Exit codes plus JSON `{"event":"error","reason":"…"}`; init maps them to `UpdateError`.

### IPC additions (exact)

| Message | Direction | Body |
|---|---|---|
| `CheckForUpdate` | shell → init | `{"url": optional}` |
| `UpdateCheckResult` | init → shell | `{"status":"up_to_date\|update_available\|staged\|error","version","size","reason"}` |
| `StartDownload` | shell → init | `{"url","sha256","size","version"}` |
| `UpdateProgress` | init → shell | `{"step":"manifest\|verify\|download\|apply","percent"}` |
| `DownloadComplete` | init → shell | `{"path","version","size"}` |
| `UpdateError` | init → shell | `{"step","reason"}` |

Reasons: `no_network`, `manifest_fetch_failed`, `manifest_signature_invalid`, `channel_mismatch`,
`same_or_older_version`, `clock_invalid`, `tls_failed`, `download_failed`,
`checksum_mismatch`, `insufficient_space`, `bundle_staged`, `busy`, `invalid_bundle`.
`ApplyUpdate` is unchanged.

### Preconditions (delegated to Sprint 47)

`CheckForUpdate` and `StartDownload` begin with one call into the time contract
([Sprint 47](Sprint-47.md) §Status and IPC) and do no network or clock work of their own:

```text
TimeStatus {}                       → {"synced","source","last_sync",...}
if !usable(clock): SyncClock {force:false} → re-read TimeStatus
usable = source ∈ {ntp, manual, rtc, floor} AND year ≥ 2024
```

Mapping to this sprint's reasons: no default route → `no_network`; S47 reports a sync failure
or an implausible clock → `clock_invalid`. Everything else proceeds.

Rationale for delegating rather than duplicating: S24 and S25 need the same answer, and a
wrong clock is a device-wide condition, not an update-specific one. If S47 has not landed, this
sprint is blocked — do not add a temporary NTP call. The QEMU/local test path may use the HTTP
override, but TLS verification is never disabled.

### Shell flow (`screen_system.c`)

States: `idle → checking → available(version,size) → downloading(%) → staged → applying →
reboot`. Errors show the reason and a Retry action. Check also detects an existing staged
bundle (`staged`). Apply remains disabled while a game runs.

### Config

- `/data/config/update-url` — manifest URL override.
- `/data/config/allow-http-update` — dev-only HTTP override (rejected in production builds).
- `PLAYOS_CHANNEL` — written into `/etc/playos/build-info` from the defconfig.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | This doc, format v3 + manifest, roadmap/SUMMARY |
| `playos-init` | PBS3 verifier + update key, `CheckForUpdate`/`StartDownload`, fetch-helper lifecycle, staging/space/one-bundle, S47 precondition mapping, `step` progress |
| `playos-refdistro` | `libcurl` + `ca-certificates` in dev/prod defconfigs; `playos-update-fetch` package; PBS3 script + update key; release manifest/signing; channel in build-info |
| `playos-shell` | Check/download/stage UI and IPC wiring in `screen_system.c` |
| `playos-runtime` | Trusted control functions and event names for the new messages |
| `playos-tools` | Optional host helper to print/verify a published manifest |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23-T1 | Spec + format/manifest decisions (this review) | `playos-spec` | done 2026-12-06 |
| S23-T2 | Update keypair + PBS3 writer/verifier + host tests | `refdistro`, `init` | not started |
| S23-T3 | `playos-update-fetch` helper (libcurl/TLS, resume, progress) + size measurement | `refdistro` | not started |
| S23-T4 | libcurl + CA certificates in defconfigs; channel in build-info; prod measurement (NTP is S47's) | `refdistro` | not started |
| S23-T5 | Manifest format + signing script + `release.yml` publishes v3 + fixed manifest assets | `refdistro` | not started |
| S23-T6 | `CheckForUpdate`: fetch, verify, channel/newer checks, staged detection | `init` | not started |
| S23-T7 | `StartDownload`: helper lifecycle, space, `.part`, resume, SHA, rename | `init` | not started |
| S23-T8 | Preconditions: call `TimeStatus`/`SyncClock`, map `no_network` vs `clock_invalid`, no clock code here | `init` | not started |
| S23-T9 | Shell UI: check → available → download progress → staged → apply/reboot | `shell` | not started |
| S23-T10 | Runtime IPC types + host tests for messages/worker parsing | `runtime`, `init` | not started |
| S23-T11 | QEMU local HTTP end-to-end; Ally GitHub E2E + tamper + rollback | all | not started |
| S23-T12 | Result, recipes, STATUS, pins, close | docs | not started |

---

## Acceptance Criteria (exit)

1. With a valid clock and network, Check reports the published version + size, or
   `up_to_date`; manifest signature and channel are enforced.
2. With no route, Check returns `no_network` (distinct from `clock_invalid`). With S47
   reporting an unsynced clock, Check asks it to sync once; success proceeds, failure returns
   `clock_invalid`. TLS verification is never bypassed and no clock code exists in this sprint.
3. Confirmed download streams progress, resumes from `.part` after interruption, verifies
   size + SHA-256, and leaves exactly one staged bundle.
4. A tampered manifest or bundle is rejected with a specific reason before any write.
5. Apply writes the inactive slot and Restart reboots into it; both payloads move together
   and 3-strike rollback still works.
6. A staged bundle makes a second download fail with `bundle_staged`; equal/older versions
   report `up_to_date`.
7. Offline USB/SD staging still works; the production image (no SSH/CLI) can update from the
   shell UI.
8. Host tests cover PBS3, manifest signature/version/channel, staging and progress parsing;
   the image-size delta for libcurl/CA is measured and recorded.
9. The release pipeline publishes `playos-update.json` + `.sig` and a v3 bundle; pins are
   bumped.

---

## Test Strategy

- **Host:** PBS3 sign/verify (tamper, truncation, bad payload), manifest detached signature,
  semver comparison, channel/version rejection, staging state machine, worker JSON parsing,
  space check.
- **QEMU/local:** HTTP override + a local static server; test check/download/resume/staging
  and error paths without GitHub. TLS path is exercised on hardware.
- **Ally:** clock precondition against S47 (synced, unsynced, no route), real GitHub release
  check, download with an interrupted network, apply, reboot, rollback of a deliberately bad
  boot payload, and the offline USB path.

---

## Risks

| Risk | Mitigation |
|---|---|
| libcurl + CA size in image | Separate helper outside PID 1; measure both dev/prod; report delta |
| Wrong clock breaks TLS | S47 provides and repairs the clock; this sprint only maps its reasons (`no_network`/`clock_invalid`); verification is never disabled |
| PID 1 stalls during download | Helper process + pipe progress; apply stays synchronous |
| Key separation failure | Dedicated update key; game key untouched; host tests use both |
| Manifest canonicalisation | Detached `.sig` over exact bytes |
| GitHub outage/rate limits | Stable latest manifest URL; configurable source; no API calls |
| Resumed object changed | Version-pinned bundle URL + final size/SHA verification |
| Stale/partial staging | `.part`, atomic rename, one-bundle policy, cleanup |
| Release pipeline drift | Task T5 updates `release.yml` and asserts v3 + manifest assets |

---

## Result

**Closed:** — (filled at close-out).
