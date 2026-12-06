# Sprint 23.1 — Update Bundle v3 and the Update Key

**Goal:** The offline foundation of internet updates: a `PBS3` bundle can be produced by the
release scripts and verified by `playos-init`, using a key that is separate from the game-manifest
key. Nothing here touches the network, the UI, or a partition.

**Primary outcome:** `scripts/create-update-bundle.sh` emits a `playosb-3` bundle carrying both
payloads; init accepts it, and flipping any single byte in the header, a payload, or the signature
makes init reject it as `invalid_bundle`.

**Status:** ✅ Done (2026-12-06) — writer, verifier and key material landed; host tests and a
script-selftest cross-check pass.

**Sequencing:** first of [Sprint 23](Sprint-23.md)'s four sub-sprints; nothing depends on it yet
except 23.2 and 23.3. Touches `playos-refdistro` (scripts, dev key) and `playos-init`
(verifier, embedded public key). Read the umbrella's **Decisions 1–3** — they are this sprint's
contract.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-init playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: the umbrella [Sprint 23](Sprint-23.md) §Contract, `scripts/create-update-bundle.sh`,
`playos-init/src/update.c` (the v1/v2 reader), `playos-init/src/security/ed25519.c`, and
`playos-init/include/playos-init/security.h`.

### State of the world (verified 2026-12-06)

- `create-update-bundle.sh` writes **v2** — magic `PBS1`, `"format":"playosb-2"`, two payloads and
  a **hex HMAC-SHA256** with a hardcoded dev key. `update.c` checks the magic once and then the
  `format` string, which is why v3 keeps `PBS1`. The S46 boot manager consumes the same bundle, so
  v2 must keep working until v3 replaces it everywhere.
- The only Ed25519 key today is the **game manifest key** (`manifest_verify.c`, `game_key.h`),
  and manifest signature checking is warn-only. It must not be reused (decision 2).
- `update_apply()` already writes a slot from verified payloads; this sprint changes only what
  "verified" means and how the file is laid out.

### Gotchas that will cost hours

- **The signature covers every preceding byte**, header included. Verify by streaming to the
  signature offset — do not re-serialise the header and hope it matches.
- **`u32` lengths are little-endian on the wire**; the existing framing helpers are a good model.
- A 64-byte raw signature is *not* the hex form the manifest key uses. Do not copy the hex path.
- Bundles are ~140 MB, and **`playos_ed25519_sign`/`_verify` take the message in memory**
  (`malloc(32 + msglen)`). Signing or verifying the file itself would need 140 MB in PID 1 — this
  is why the signature covers the header, which commits to every payload hash. Do not "simplify"
  it back to a whole-file signature.
- Payload hashing must be streamed (the existing `sha256.c` is incremental); never `read()` a
  payload into a buffer to hash it.
- The magic stays `PBS1`; `update.c` already checks one magic and then the `format` string. A new
  magic would force a dual-magic reader for v1/v2.
- Keep v1/v2 readable: `make update-bundle` and the QEMU pivot checks still produce them until
  23.2 flips the pipeline.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 23.1 — Update Bundle v3 and the Update Key.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-23.md (the contract) and
Sprint-23.1.md (this sprint), then playos-refdistro/scripts/create-update-bundle.sh and
playos-init/src/update.c.

WORK ISOLATED: playos-refdistro and playos-init only. No network code, no UI, no release
workflow. The close-out task S23.1-T5 is coordinator-owned — do NOT do it.

DELIVERABLE: a PBS3 bundle with both payloads and a raw Ed25519 signature verifies in init; any
single-bit change in a header field, a payload, or the signature is rejected; v1/v2 still load;
host tests cover all of it; the update public key is embedded from keys/dev/update-key.pub.

FIRST ACTIONS: generate the dev keypair, write the v3 writer into the script, then the verifier
and tests. Run `ctest` in playos-init before finishing.
```

---

## Design

Writer (shell script) and verifier (C) must agree byte for byte:

```
offset 0        4B   "PBS1"            (PLAYOS_UPDATE_MAGIC — unchanged)
offset 4        4B   u32 LE header_len
offset 8        ..   header JSON, exactly header_len bytes (no padding, no trailing newline)
                      then rootfs payload (payloads[0].size)
                      then boot payload   (payloads[1].size)
                      then 4B u32 LE sig_len = 64
                      then 64B raw Ed25519 signature over the header bytes [8, 8 + header_len)
```

The signed message is the header byte range, not a rebuilt string: the writer must hand the exact
bytes it wrote to the signer, and the verifier must pass the exact bytes it read.

Header fields are exactly as in the umbrella. The verifier:

1. checks magic (`PBS1`) and that `header_len` fits in the file and under
   `PLAYOS_UPDATE_HEADER_MAX`;
2. parses the header, requires `format == "playosb-3"`, `sig_alg == "ed25519"`, exactly two
   payloads in order `rootfs`, `boot`;
3. requires `st_size == 8 + header_len + sizes + 4 + 64` (truncation and trailing junk both fail);
4. reads the signature, and **verifies it over the header bytes** with the embedded update key;
5. verifies each payload's SHA-256 by streaming from its offset;
6. fills `struct update_info` (`format`, `version`, `payload_count`, `payloads[]` with offsets,
   sizes and hashes) — `update_apply()` re-runs `update_verify()` today, so no new plumbing is
   needed.

Exit paths reuse the existing `UPDATE_*` codes; a new `UPDATE_ERR_SIGNATURE` maps to
`invalid_bundle` for the IPC layer (23.3 uses it).

### Key material

```
keys/dev/update-key.sec     # 32-byte seed, mode 0600, dev only
keys/dev/update-key.pub     # 32-byte public key
scripts/gen-update-key.sh   # refuses to overwrite an existing key
playos-init/include/playos-init/update_key.h   # generated, checked in
```

`update_key.h` is generated from the `.pub` by a script the build can run
(`scripts/embed-update-key.sh`), so rotating the dev key is one command, not an edit.

Signing happens in the **writer script** via `python3` + `cryptography`, exactly as
`scripts/sign-manifest.sh` already signs game manifests. No C signer is added: `playos_ed25519_sign`
takes the message in memory, and adding a file-streaming signer to the trusted core for a build-time
step would be the wrong trade.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | v3 writer in `create-update-bundle.sh`, `gen-update-key.sh`, `embed-update-key.sh`, dev keypair |
| `playos-init` | `update_key.h`, v3 parse + signature verify in `update.c`, payload offsets to `update_apply()` |
| `playos-spec` | This sub-sprint, umbrella cross-link |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S23.1-T1 | Dev update keypair (`update-key.sec` = 64 hex chars of a 32-byte seed, `update-key.pub` = 32 raw bytes, matching the manifest key's convention), generator, embedded `update_key.h` | `refdistro`, `init` | not started |
| S23.1-T2 | v3 writer in `create-update-bundle.sh` (both payloads, header, signature over the header bytes; `--selftest` runs the C verifier on its own output) | `refdistro` | not started |
| S23.1-T3 | v3 verifier in `update.c` + payload offsets; keep v1/v2 readable | `init` | not started |
| S23.1-T4 | Host tests: valid, tampered header/payload/sig, truncated, wrong key, v2 still loads | `init` | not started |
| S23.1-T5 | Close-out: pins, STATUS, result | docs | coordinator |

---

## Acceptance Criteria (exit)

1. `create-update-bundle.sh --rootfs X --boot Y --version V` emits a file whose `format` is
   `playosb-3` and whose signature verifies against `update-key.pub` over the header bytes.
2. The verifier returns both payload offsets and sizes matching the header.
3. Flipping one bit in the header, in either payload, or in the signature is rejected
   (`invalid_bundle`) before any payload is read — the header bit-flip fails the signature, the
   payload bit-flips fail their hashes.
4. Truncating the file by one byte, or appending one byte, is rejected.
5. A bundle signed with a different key is rejected.
6. A `playosb-2` bundle from the current pipeline still verifies (development path unbroken).
7. Host tests cover 1–6 and run under `ctest`.
8. Nothing in this sprint opens a socket, spawns a process, or writes a partition.

---

## Test Strategy

- **Host (`playos-init` `ctest`):** a `test_update_v3` target that builds bundles in the test's
  own temp directory byte-wise (so the test does not depend on the shell script), then exercises
  every rejection: header bit flip, payload bit flip, sig bit flip, truncation, extension, wrong
  key, wrong format string, wrong payload order, absurd sizes.
- **Script:** a `--selftest` mode in `create-update-bundle.sh` that produces a tiny bundle and
  asks `test_update_v3` to verify it, so writer and reader cannot drift apart silently.

## Risks

| Risk | Mitigation |
|---|---|
| Writer and verifier disagree on a byte | the script's `--selftest` runs the C verifier on the script's own output |
| A rejected bundle corrupts a slot | verification happens before `update_apply()` is called; no write path is added here |
| Dev key leaks into a production path | the key lives in `keys/dev/`, and production key handling is explicitly post-MVP |

---

## Result

**Shipped**

| Repo | Commit | Content |
|---|---|---|
| `playos-init` | `70b0227` | `update_key.h` (embedded public key), v3 branch in `update_verify()`, shared streamed payload hashing, `update_verify_with_pk()` test seam, `test_update_v3` |
| `playos-refdistro` | `4aa86e6` | `gen-update-key.sh`, `embed-update-key.sh`, dev `update-key.{sec,pub}`, v3 writer in `create-update-bundle.sh`, `--selftest` |

**Verified**

- `playos-init` 8/8, including the new `update_v3` target.
- `create-update-bundle.sh --selftest` builds a bundle and has the **C verifier** check it
  (`verified: format=playosb-3 version=0.0.0 payloads=2`), so writer and reader cannot drift
  apart unnoticed.
- A real bundle from the script (7378 bytes: 5000-byte rootfs + 2019-byte boot) verifies, and
  the rejection matrix behaves as specified:

| Mutation | Result |
|---|---|
| version digit flipped in the header (JSON still valid) | `signature_invalid` |
| header made unparseable | `invalid_bundle` |
| one payload byte flipped | `invalid_bundle` (hash) |
| one signature byte flipped | `signature_invalid` |
| truncated by one byte | `invalid_bundle` |
| one byte appended | `invalid_bundle` |

**Notes for the next sub-sprint**

- 23.2 signs a manifest with the same dev seed; `sign-manifest.sh` already shows the python
  pattern.
- `update_verify()` still accepts v1/v2 (HMAC), so `make update-bundle` and the QEMU pivot checks
  keep working until 23.2 flips the pipeline to publish v3 only.
- A test that searches a bundle with `strstr()` from offset 0 stops inside the NUL bytes of the
  header-length field — start at offset 8.
