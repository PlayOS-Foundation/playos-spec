# Sprint 23.2 — Release Artifacts and the Signed Manifest

**Goal:** Every tagged release publishes exactly what a device needs to update itself: one `PBS3`
bundle, `playos-update.json`, and `playos-update.json.sig` — under fixed asset names — with the
release channel baked into the image it belongs to.

**Primary outcome:** pushing a `v*` tag produces those three assets on the GitHub release, the
manifest's bundle hash and size match the published bundle, and the signature verifies with the
update public key.

**Status:** 🟡 Specified (2026-12-06) — implementation not started.

**Sequencing:** after [23.1](Sprint-23.1.md) (it produces the v3 bundle this publishes). Purely
supply-side: shell scripts and CI, no C. [23.3](Sprint-23.3.md) consumes the manifest it creates.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec; do git -C "$d" status -sb; done
```

Then read: umbrella [Sprint 23](Sprint-23.md) §Contract (manifest shape, decisions 3, 8, 9, 12),
`.github/workflows/release.yml`, `scripts/create-update-bundle.sh`, `scripts/sign-manifest.sh`.

### State of the world (verified 2026-12-06)

- `release.yml` still builds a **v1 rootfs-only** bundle and publishes no manifest at all.
- `/etc/playos/build-info` carries version, spec, shell and kernel commits but **no channel**.
- `sign-manifest.sh` exists for the game-manifest key; the update manifest needs its own key
  (23.1) and a detached-signature mode.

### Gotchas that will cost hours

- **`releases/latest/download/<asset>` is only stable if the asset name never changes.** The
  manifest and its signature must be published under those two exact names on *every* release.
- **The manifest must describe the final, published bundle bytes** — sign and hash after any
  zip/upload step that could alter the file, not before.
- **A tag build must not publish a v2 bundle.** Assert the format string in CI rather than
  trusting the script's default.
- GitHub rewrites nothing, but a re-used tag can leave stale assets; the workflow must upload
  with `--clobber`.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 23.2 — Release Artifacts and the Signed Manifest.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-23.md and Sprint-23.2.md,
then playos-refdistro/.github/workflows/release.yml and scripts/sign-manifest.sh.

WORK ISOLATED: playos-refdistro only (scripts, workflow, defconfigs for the channel). The
close-out task S23.2-T6 is coordinator-owned — do NOT do it.

DELIVERABLE: a tag build produces playosb-3 + playos-update.json + playos-update.json.sig under
fixed names; the manifest hash/size match the bundle; the signature verifies with update-key.pub;
build-info carries PLAYOS_CHANNEL; a human can check a downloaded release with one script.

FIRST ACTIONS: write the manifest writer and the detached signer, wire both into release.yml,
add the channel to build-info, then dry-run the whole thing locally with the dev key.
```

---

## Design

### Scripts

| Script | Purpose |
|---|---|
| `scripts/write-update-manifest.sh` | Given a bundle path, version and channel, emits the manifest JSON with the exact bytes and the bundle's SHA-256/size |
| `scripts/sign-update-manifest.sh` | Detached Ed25519 over the manifest bytes → `.sig` (raw 64 bytes) |
| `tools/playos-update-verify` (host, small C or shell) | Given a manifest + sig + bundle, verifies all three the way a device would |

The manifest is written with a fixed key order and no trailing whitespace, because the signature
covers exact bytes and CI must reproduce them.

### Workflow

`release.yml` gains, after the bundle is built:

1. assert `PBS3` magic and `"format":"playosb-3"` in the header;
2. write the manifest, sign it;
3. upload `playos-<tag>-<target>-update.playosb`, `playos-update.json`,
   `playos-update.json.sig` with `--clobber`;
4. fail the job if any of the three is missing afterwards.

### Channel

`PLAYOS_CHANNEL` is set per defconfig (`dev` for the dev images, `prod` for production) and written
into `/etc/playos/build-info` by the existing devd metadata hook. Releases from `dev-v*` tags carry
`channel:"dev"`; `v*` carries `prod`. The device rejects a manifest whose channel differs.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | manifest writer, detached signer, `playos-update-verify`, `release.yml`, `PLAYOS_CHANNEL` in defconfigs + build-info |
| `playos-spec` | This sub-sprint |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23.2-T1 | `write-update-manifest.sh` (byte-exact JSON, hash, size) | `refdistro` | not started |
| S23.2-T2 | `sign-update-manifest.sh` (detached, raw 64 bytes) | `refdistro` | not started |
| S23.2-T3 | `release.yml`: v3 assert, manifest + sig, fixed names, `--clobber` | `refdistro` | not started |
| S23.2-T4 | `PLAYOS_CHANNEL` in every defconfig and in `build-info` | `refdistro` | not started |
| S23.2-T5 | `playos-update-verify` host tool + a local dry-run recipe | `refdistro` | not started |
| S23.2-T6 | Close-out: STATUS, recipe 12 (releases), result | docs | coordinator |

---

## Acceptance Criteria (exit)

1. A local dry run (`make update-bundle` + the three scripts) produces the three artifacts in one
   directory, and `playos-update-verify` accepts them.
2. The manifest's `bundle_sha256` and `bundle_size` match the bundle byte for byte.
3. Flipping one byte in the manifest makes the signature check fail; flipping one byte in the
   bundle makes the hash check fail.
4. A tag build uploads the three assets under the fixed names and fails if any is absent.
5. `/etc/playos/build-info` in a dev image says `PLAYOS_CHANNEL=dev`, and a production image says
   `prod`.
6. CI asserts the bundle is `playosb-3`; a v1/v2 artifact fails the job.

---

## Test Strategy

- Local: the dry run above, run from `scripts/` with the dev key, on a tiny bundle.
- CI: a `workflow_dispatch` dry-run input that builds the artifacts without publishing, so the
  pipeline can be exercised without tagging.
- Negative: a deliberately edited manifest and a deliberately truncated bundle, both rejected by
  `playos-update-verify`.

## Risks

| Risk | Mitigation |
|---|---|
| Signing before a byte-changing upload step | sign and hash the file that gets uploaded; verify the published asset afterwards |
| Two channels sharing one release | separate tag prefixes and a channel field checked on the device (23.3) |
| A stale asset from an earlier run | `--clobber` upload and an explicit post-upload presence check |
