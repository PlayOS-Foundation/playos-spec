# Sprint 174 — Sandboxed glibc Guest Runtime (runtime package, compat root, SDK profile)

**Goal:** Let PlayOS run dynamically linked **glibc x86_64 games and apps** as sandboxed
guests — launched from the Library/Store, presented through the existing
`playos-compositor` (xdg-shell + EGL/Vulkan), with the shell, overlay, OSK, reserved
buttons, first-frame rule, background/terminate lifecycle and the Landlock/seccomp/uid
sandbox all in place — while the PlayOS system stays **musl-only**: glibc arrives solely as
a signed **distribution runtime package** (`.gpk` type `runtime`) and an **SDK `device-glibc`
profile**, never as the system libc.

**Primary outcome:** after `playos-runtime` installs the signed glibc runtime package, an
app whose manifest declares `"runtime": "glibc-2.4x"` (SDK-built or third-party, libc
verified from ELF `PT_INTERP`) launches from the Library: `playos-init` builds a per-app
compat root in a private mount namespace, applies the sandbox, the app presents through the
compositor, and SYSTEM/QUICK/overlay/OSK/background/SUSPEND/TERMINATE behave as for a musl
game. `/lib/ld-musl-x86_64.so.1` remains the only system libc and no PlayOS component links
glibc.

**Status:** 🟡 Specified (2027-01-02) — implementation not started; implementation-ready.
Operator-gated on ADR-0028 approval (musl system + sandboxed guest-runtime exception),
runtime signing-key policy and the V1 “Wayland only, no Xwayland” scope confirmation
(S174-T1); code tasks can proceed with dev keys and no X11.

**Sequencing:** builds on S24/S119/S121 (Store client/worker, icon cache), S132 (deltas),
S145/S158 (unsigned `meta.json` / `apps/{id}` metadata), S154 (licensing/notices), S157/S173
(device/community tiers, optional), and the existing S12 sandbox, S56 game-window contract
and S135 desktop-session glibc builds. Touches `playos-spec`, `playos-init`,
`playos-refdistro`, `playos-platform-api`, `playos-tools`, `playos-marketplace`,
`playos-shell`, `playos-samples`, `playos-memorymap`. **No `playos-compositor`, `playos-cloud`
or `playos-runtime` protocol change** (presentation/lifecycle contracts stay as they are).
No OS/kernel change beyond what the runtime package ships.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-init playos-refdistro playos-platform-api playos-tools playos-marketplace playos-shell playos-samples playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, `playos-spec/src/security-model.md` §7 (Landlock
allowlist), `playos-spec/src/game-window-contract.md`, `playos-spec/src/package-format.md`,
`playos-spec/src/architecture.md` §14 (non-goals), ADR-0003, `playos-init/src/supervisor.c`
(game spawn ~line 2860–3100) + `src/security/{landlock,seccomp_filter,sandbox}.c`,
`playos-refdistro/scripts/export-sdk.sh`, `playos-marketplace/internal/gpk/gpk.go`,
`playos-marketplace/internal/httpapi/server.go` (meta/apps view), and
`playos-spec/src/desktop-session.md` (existing host-glibc build).

### State of the world (verified 2027-01-02)

- **System libc is musl only:** `BR2_TOOLCHAIN_BUILDROOT_MUSL=y`, ADR-0003, and
  `architecture.md` §14 lists “libc other than musl — musl only”. Rootfs has
  `/lib/ld-musl-x86_64.so.1` + musl `/usr/lib`; **no `/lib64/ld-linux-x86-64.so.2`, no
  `libc.so.6`, no `libstdc++.so.6`, no `/etc/ld.so.cache`**.
- **Spawn path:** `playos-init/src/supervisor.c` validates the manifest (`api_version`,
  `executable`), sets a fixed env (`XDG_RUNTIME_DIR=/run/playos`,
  `WAYLAND_DISPLAY=playos-0`, `PLAYOS_GAME_ID|PROFILE_ID|INSTALL_PATH|SAVE_PATH|CACHE_PATH`,
  `PLAYOS_LAUNCH_TOKEN`, optional `PLAYOS_LIFECYCLE_FD`, `PLAYOS_ACCOUNT_FD`,
  `PLAYOS_METRICS` on dev images), redirects stderr to `/data/log/game-<id>-stderr.log`,
  then `no_new_privs` → Landlock → cred drop (uid/gid 1001, groups audio/render/input) →
  seccomp → `chdir(game_dir)` → `execl(exe_path, exe_path, NULL)`. **No `HOME`/`XDG_*`
  config dirs; no argv.**
- **Landlock allowlist** (`security-model.md` §7, `landlock.c`): game dir RO+exec; profile
  saves/cache RW; `/tmp`; `/run/playos` read/exec; `/lib`, `/usr/lib` RO+exec; `/dev/snd`,
  `/dev/input`, `/dev/dri`, `/dev/shm`; `/etc/asound.conf`; `/run/resolv.conf`; `/etc`
  read/list; `/usr/share/alsa`; `/usr/share/vulkan/icd.d`; `/usr/share/glvnd`;
  `/run/media/sdcard`. Denied: `/proc`, `/sys`, `/bin`, `/lib64`, `/usr/share/fonts|zoneinfo`,
  other games/profiles, control/compositor sockets, DRM primary nodes, `/data/config|log`.
- **seccomp** (`seccomp_filter.c`): deny-list (x86_64 numbers) — mount/umount2/pivot_root/
  chroot/acct/swap*/quotactl/_sysctl/uselib/module syscalls; setuid/setgid/setre*/setfs*/
  capset; ptrace/process_vm_*; reboot/kexec*/settimeofday/clock_settime/adjtimex/sethostname/
  setdomainname/iopl/ioperm/personality/vhangup/mknod; **unshare/setns**;
  seccomp/bpf/perf_event_open/userfaultfd; add_key/request_key/keyctl; name/open_by_handle_at.
  Everything else is **allowed** — `rseq`, `membarrier`, `statx`, `clone3`, `futex`,
  `prlimit64`, `getrandom`, `execve`, `fork` pass.
- **Game-window contract:** games present via `wl_compositor` (≤4) + `xdg_wm_base` (v1) +
  EGL/Vulkan; the compositor assigns the game role to an unclaimed toplevel while
  foreground state is `GAME_STARTING+` (no app-id/token check); first frame flips to
  `GAME_FOREGROUND`. Seat forwards pointer/touch only and consumes reserved buttons; gamepad/
  keyboard come via `libplayos` evdev (a raw-evdev glibc app would see reserved buttons).
- **Store/package facts:** `.gpk` header has `app_id`, `type` (**worker validator accepts only
  `game` today — `gpk.go` rejects others with `unsupported_type`**), `version`, `api_version`,
  `architecture`, `graphics`, `installed_manifest`, `files`, `merkle_root`, `sig_alg`;
  unknown header fields are ignored. **`catalog-v1` is strict** (`additionalProperties: false`,
  item `type` enum `game|theme`) — **do not change signed catalog v1**; app display metadata
  comes from unsigned `meta.json` / `apps/{id}` (S145/S158: architecture, publisher, categories,
  channels…). SDK export (`playos-refdistro/scripts/export-sdk.sh`) exports a musl toolchain
  + `libplayos` + headers/libs; the SD**K desktop profile builds host glibc** binaries (not
  shippable; provenance for glibc builds already exists via S135 `desktop-session.md`).
- **Manifest schema** (`game-manifest-v1`): required `id,name,version,executable,api_version,
  architecture`; `additionalProperties: true` (unknown fields ignored). No `runtime`/`libc`
  field yet.
- **No glibc runtime, runtime package, compat root, or runtime metadata exists.**

### Gotchas that will cost hours

- **Keep `catalog-v1` byte-format unchanged.** “runtime needed” must flow via unsigned
  metadata (`meta.json` / `apps/{id}` `runtime` field) + gpk header; do not add fields to the
  signed `catalog-v1` schema (strict allowlist; S145 rule) — a catalog v2 is a separate decision.
- **The store-worker gpk validator today rejects any `type` other than `game`** — add
  `runtime` to the allowed type set (and to `playos pkg`/publish validation) before publishing
  a runtime package; keep `theme` handling unchanged.
- **`PT_INTERP` detection is the source of truth for libc.** glibc x86_64 binaries carry
  `/lib64/ld-linux-x86-64.so.2`; musl carries `ld-musl-x86_64.so.1`. `playos validate/publish`
  must read the ELF interpreter (stdlib Python, parse PT_INTERP program header) and reject a
  glibc binary without `runtime` or a musl binary with `runtime` — this also closes
  `TOOLS-01`/`TOOLS-05` from the memory map.
- **Landlock after the compat root.** Apply Landlock **after** creating the mount namespace
  and pivoting/chrooting into the compat root, and express the rules with the compat-root
  paths. The sandbox order stays: `no_new_privs` → (as root) `unshare(CLONE_NEWNS)` + compat
  root build → Landlock → cred drop → seccomp → `chdir` → `exec`.
- **No `/proc` inside the guest (v1).** The host `/proc` must not be visible; do not mount
  proc in the compat root in v1 unless a documented, bounded `runtime.proc` trait is designed
  (some engines read `/proc/self/maps|exe`); record it as a known limitation and fail-safe.
- **`unshare`/`setns` stay denied for guests** — bubblewrap/Flatpak/Snap/containers do not
  work and must not become workarounds; the namespace is created by root init, not by the app.
- **Bind-mount the Wayland socket path**, not just `/run/playos` blindly: bind
  `/run/playos` read-only (the compositor socket `playos-0` must be connectable by pathname
  inside the compat root); never expose `control.sock`/`compositor.sock` (they are not in the
  guest’s `/run/playos` view if you bind only the Wayland socket file — prefer binding the
  single socket path).
- **Dev nodes are bind-mounts, not “/dev”: ** bind `/dev/snd`, `/dev/input`, `/dev/dri`,
  `/dev/shm` at the same paths; do not expose a full devtmpfs; DRM primary nodes stay denied
  by the `drm` group (DAC) as today.
- **`execl` is bare (`argv[0]` only) and env has no `HOME`** — runtime guests need
  `HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`, `XDG_STATE_HOME`, `LANG=C.UTF-8`,
  `TMPDIR=/tmp` added and mapped to a new `/data/profiles/<profile>/home/<game>` (RW,
  Landlock rule) or the existing cache/save dirs; decide and document once.
- **Runtime version symbols are the #1 support failure.** A binary built against glibc 2.39
  cannot run on a 2.36 runtime (`version 'GLIBC_2.39' not found`). Pin the runtime baseline,
  put `runtime` in the manifest, validate it at publish, and show a clear install-time error.
- **Don’t let a glibc guest get a writable runtime.** `/data/runtimes/` is root-owned 0755,
  files 0644/0755, never owned by 1001; Landlock gives the guest RO on runtime paths; the
  store worker installs/updates the runtime as root.
- **Reserved buttons with raw-evdev glibc apps:** SDL/evdev reads `/dev/input` directly and
  bypasses the compositor’s seat-layer reserved-button stripping. The SDK glibc profile
  links the glibc `libplayos`/SDL shim (proper path); unmodified apps are
  community/experimental and the caveat is documented — do not promise masking for them.
- **Lifecycle fallback already works:** a guest that ignores `PLAYOS_LIFECYCLE_FD` still
  gets `SIGTERM` on TERMINATE and `SIGSTOP` on BACKGROUND (compositor/init unchanged). Do not
  add compositor logic for glibc apps.
- **Runtime signing key:** runtime packages are first-party distribution artifacts — only
  the PlayOS distribution key allowlist may sign them; publishers cannot upload `type:
  runtime` (publish path rejects it). Use dev keys for tests, record which key signed evidence.
- **Image size/ABI:** the runtime is **not** embedded in the rootfs; the image only gains
  small musl launch code in `playos-init`. Do not grow the A/B rootfs payload with Mesa/glibc.
- **Licensing:** glibc is LGPL-2.1+, libstdc++/libgcc are GPL-3.0 with GCC Runtime Library
  Exception, Mesa/wayland/libdrm MIT, alsa LGPL-2.1+, freetype FTL/LGPL, fontconfig MIT,
  SDL zlib. Runtime payload must carry notices + license texts + source offer; S154
  `tools/check-license.sh` and `make legal-info` must include the runtime output.
- **Concurrent shared files:** `playos-marketplace` gpk/httpapi, `playos-shell` store screens
  and `playos-refdistro` scripts are active areas — check `git status` in each repo first;
  prefer additive changes and rebase.
- **Don’t fork `security-model.md`.** Amend it (compat-root section + allowlist additions)
  rather than documenting the guest sandbox only in the sprint.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 174 — Sandboxed glibc Guest Runtime (runtime package, compat
root, SDK profile).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-174.md — the complete,
agent-ready spec — plus playos-spec/src/security-model.md, game-window-contract.md,
package-format.md, architecture.md §14, ADR-0003, playos-init/src/supervisor.c and
src/security/, playos-refdistro/scripts/export-sdk.sh, playos-marketplace/internal/gpk/gpk.go,
playos-platform-api, playos-tools/sdk/py/playos_cli/.

CONSTRAINT (owner decision, 2027-01-02): the PlayOS system stays musl-only. glibc must
never be linked by init/compositor/shell/overlay/Store; it exists ONLY as a signed
distribution runtime package (gpk type "runtime", root-owned under /data/runtimes/) plus an
SDK "device-glibc" profile, launched as a sandboxed guest inside the existing PlayOS
session (compositor/xdg-shell/overlay/OSK/reserved buttons/lifecycle/sandbox preserved).
X11/Xwayland, Qt/GTK runtimes, Flatpak/Snap, Steam/Proton and 32-bit multilib are out of
scope (follow-up decisions).

WORK IS ISOLATED: playos-spec (ADR-0028 + compat-runtime contract + schema/contract edits +
this sprint/Result/roadmap), playos-init (manifest runtime field, mount-ns compat root,
env/Landlock/seccomp updates, tests), playos-refdistro (glibc runtime build/package/export
+ legal-info), playos-platform-api (glibc libplayos build), playos-tools (SDK device-glibc
profile, PT_INTERP libc detection in validate/publish, pkg type runtime, docs/skills),
playos-marketplace (gpk type runtime + runtime header, meta/apps runtime field, worker
runtime install/verify/dependency), playos-shell (requires-runtime badge/install flow),
playos-samples (glibc reference sample), playos-memorymap (roadmap page/STATUS).

DELIVERABLE: ADR-0028 + spec contract; signed runtime package built by refdistro (glibc,
libstdc++/libgcc, Mesa EGL/GLES/Vulkan, libwayland, libasound, SDL2/SDL3 + glibc libplayos
shim, notices); playos-init compat root (mount ns, bind map, pivot/chroot, env, Landlock/
seccomp, failure paths) verified by tests; SDK device-glibc profile producing runnable
glibc apps and validate/publish enforcing the runtime field from ELF PT_INTERP; store-worker
runtime provisioning + shell badge; QEMU + device evidence for a glibc Wayland app with
overlay/OSK/reserved-buttons/background/terminate; close-out Result.

STOP at operator gating: no runtime signing-key change, no catalog-v1 change, no Xwayland,
no glibc in the rootfs, no publishing to the live Store without owner approval. Run
playos-init ctest, marketplace Go tests, SDK tests/check-sdk-docs.sh, spec check-sprints.sh
+ mdbook build; commit/push per repo with `subsystem: imperative summary`.
```

---

## Decisions locked

1. **System libc remains musl.** ADR-0003 is preserved; a new **ADR-0028** defines the
   single exception: a glibc **guest runtime** exists only as (a) a signed distribution
   runtime package under `/data/runtimes/` and (b) an optional runtime inside a per-app
   compat root. No PlayOS component (`playos-init`, `playos-compositor`, `playos-shell`,
   `playos-overlay`, `playos-runtime`, `playos-platform-api`, `playos-net`, recovery,
   installer) may link glibc; the rootfs stays glibc-free.
2. **Runtime delivery = distribution package.** A `.gpk` of `type: "runtime"` (new allowed
   type in gpk/marketplace; **catalog-v1 unchanged**), id `com.playos.runtime.glibc-2.4x`
   (exact baseline decided at build; package version independent), installed by
   `playos-store-worker` as root to `/data/runtimes/<runtime-id>/<version>/` (0755 root:root,
   RO for guests), verified (Ed25519 signature + merkle hashes, same GPK1 verify path) before
   install, updatable, removable when unused. Dev images may preinstall it via an explicit
   dev-only option; production images do not embed it. Runtime packages may be signed only by
   the PlayOS distribution key allowlist; publisher uploads of `type: runtime` are rejected.
3. **Runtime contents (v1):** glibc `ld-linux-x86-64.so.2` + `libc.so.6`/`libm`/`libdl`/
   `librt`/`libpthread` (2.34+ unified), `libstdc++.so.6`, `libgcc_s.so.1`; **glibc-built**
   `libplayos.so` (from `playos-platform-api`, same source) and PlayOS-patched SDL2/SDL3;
   `libasound.so.2`; `libwayland-client.so.0`, `libwayland-egl.so.1`; `libdrm.so.2`;
   `libudev.so.1`; `libxkbcommon.so.0`; Mesa `libEGL`, `libGLESv2`, `libGL`, `libgallium`,
   Vulkan loader + RADV ICD (ACO, no LLVM unless required); `libfontconfig`, `libfreetype`,
   `libharfbuzz`; `zlib`, `libpng`; `ld.so.cache` + `ld.so.conf`, `nsswitch.conf`, minimal
   `passwd`/`group`, `asound.conf`, `fonts.conf`; `THIRD_PARTY_NOTICES.md` + license texts +
   source-offer pointer. **Not included:** Qt/GTK, X11/Xwayland, Pulse/PipeWire, D-Bus,
   Flatpak/Snap/bubblewrap, 32-bit multilib, Steam/Proton.
4. **Build source:** `playos-refdistro` builds the runtime in a **separate glibc Buildroot
   output** (`br2-external` config `playos_glibc_runtime_defconfig` → `output/glibc-runtime`),
   not in the musl image build; `scripts/build-glibc-runtime.sh` exports the runtime sysroot
   and packs it into the signed `type: runtime` `.gpk` deterministically (`scripts/`
   verification + size budget). `export-sdk.sh` additionally exports the matching glibc
   toolchain/sysroot (`sdk/glibc/` + pkg-config) and the runtime package reference for
   tests so the SDK can build `device-glibc` apps.
5. **Manifest/gpk metadata (additive):** manifest optional `"runtime": "glibc-2.4x"`
   (absent = musl; `game-manifest-v1` schema + validator + docs); `.gpk` header optional
   `"runtime"` + `type: "runtime"`; `playos validate/publish` reads ELF `PT_INTERP` and
   enforces runtime↔libc consistency (`ld-linux-x86-64.so.2` ⇒ runtime required;
   `ld-musl-x86_64.so.1` ⇒ runtime forbidden; mismatch = hard error; closes TOOLS-01/05);
   `meta.json` and `apps/{id}` metadata views gain `runtime` (and `type: runtime` entries
   are excluded from Store browse/Library listings); signed `catalog-v1` is **not** changed.
6. **Compat root launch (`playos-init`).** When manifest has `runtime`, the child (still
   root, after `fork`, before Landlock) does: `unshare(CLONE_NEWNS)` + make mounts private;
   create a tmpfs root + bind-mount the compat tree; `pivot_root` (or `chroot`) into it;
   then the existing order — Landlock (compat-root paths), cred drop, seccomp, `chdir`,
   `execl` the executable so its `PT_INTERP` `/lib64/ld-linux-x86-64.so.2` resolves inside
   the compat root. A testable pure builder (like `playos_landlock_paths`) produces the
   mount/bind/env plan; failure to build the compat root or missing/mismatched runtime aborts
   the launch with a clear `sup` log line and a non-zero exit (no silent musl fallback).
7. **Compat root layout (v1):**

   | Path in guest root | Source | Mode |
   |---|---|---|
   | `/lib`, `/lib64`, `/usr/lib` | runtime dirs (`/data/runtimes/<id>/<ver>/lib*`) | RO |
   | `/usr/share/{alsa,fonts,zoneinfo,vulkan,glvnd,xkb}` | runtime and/or rootfs shares | RO |
   | `/etc` (ld.so.cache, ld.so.conf, nsswitch.conf, passwd, group, asound.conf, fonts.conf, resolv.conf→/run/resolv.conf) | runtime `/etc` | RO |
   | `/bin/sh` | trusted musl busybox from rootfs | RO |
   | `/data/games/<id>` | app dir | RO (existing Landlock rule) |
   | `/data/games/<id>` sibling paths `/data/profiles/<p>/{saves,cache}/<id>` | profile dirs | RW |
   | `/data/profiles/<p>/home/<id>` (new) | `HOME`/`XDG_*` | RW |
   | `/tmp`, `/dev/shm` | tmpfs / bind | RW |
   | `/dev/snd`, `/dev/input`, `/dev/dri` | bind (same paths) | as today (DAC + Landlock) |
   | `/run/playos/playos-0` (Wayland socket) | bind single file/sock | connect |
   | `/proc`, `/sys`, host `/etc`, other `/data` trees | **not mounted** | denied |

   Bind paths that the guest needs at their original absolute paths (`/data/...`, `/dev/...`,
   `/run/playos/...`) are bind-mounted inside the compat root at the same paths so
   `PLAYOS_INSTALL_PATH`/`PLAYOS_SAVE_PATH`/`PLAYOS_CACHE_PATH` and the Wayland env stay valid.
8. **Env additions for runtime guests:** `HOME=/data/profiles/<p>/home/<id>`,
   `XDG_CONFIG_HOME=$HOME/.config`, `XDG_DATA_HOME=$HOME/.local/share`,
   `XDG_STATE_HOME=$HOME/.local/state`, `XDG_CACHE_HOME=/data/profiles/<p>/cache/<id>`,
   `TMPDIR=/tmp`, `LANG=C.UTF-8`; existing `PLAYOS_*`, lifecycle/account fds unchanged.
   The new `home/` directory is created (0700, uid 1001) before drop and added to the
   Landlock allowlist for runtime guests only (native musl games keep today’s rules).
9. **Sandbox invariants (unchanged order, extended allowlist):** `no_new_privs` →
   mount-ns/compat root (root) → Landlock (runtime RO + compat-root layout + legacy rules) →
   cred drop (uid/gid 1001, groups audio/render/input) → seccomp → `chdir` → `exec`. `/proc`
   and `/sys` stay unmounted; `unshare`/`setns`/`ptrace`/`userfaultfd`/`personality` stay
   denied for guests (the namespace is created by init, not the app); runtime dirs are RO and
   root-owned; no setuid binaries in the runtime; `security-model.md` gets a “glibc guest
   compat root” section; `test_security` gains glibc-guest cases.
10. **PlayOS session behaviour is unchanged and preserved:** presentation = xdg-shell +
    EGL/Vulkan (`game-window-contract.md`); first-frame rule, foreground/overlay/OSK,
    SYSTEM/QUICK reserved buttons (compositor seat layer), `BACKGROUND`→SIGSTOP,
    `TERMINATE`→SIGTERM→SIGKILL, `SUSPEND`/`RESUME`, launch token/account fd — all exactly
    as today. Lifecycle is **optional** for guests (glibc `libplayos` reads
    `PLAYOS_LIFECYCLE_FD`; apps that ignore it rely on the existing signal fallback). Input:
    the SDK glibc profile links `libplayos` (glibc) or patched SDL2/SDL3, so controller,
    haptics, logging, account/cloud work and reserved buttons are masked properly; unmodified
    raw-evdev apps work via `/dev/input` + `input` group with the documented reserved-button
    caveat (community/experimental).
11. **SDK `device-glibc` profile:** `playos build --profile device-glibc` (or `--libc glibc`)
    compiles against the exported glibc toolchain/sysroot and links glibc `libplayos`/SDL3;
    `playos new`/templates keep **musl as the default**; a `samples/glibc-reference` sample
    (SDL3-based Wayland app) exercises presentation/lifecycle/input and is built in CI;
    `playos validate`/`publish` set/verify the `runtime` field; SDK docs + `playos` skill
    updated (musl default, glibc guest option, runtime requirement, limitations).
12. **Store distribution flow:** on installing an app whose metadata declares `runtime`, the
    store client/worker ensures the runtime package is installed: fetch `apps/{id}` metadata
    for the runtime app, download + verify + install to `/data/runtimes/` (progress in
    Downloads), then install the app; if the runtime is unavailable/offline the app install
    reports a clear error. `playos-store-worker` tracks runtime installs/refcounts (uninstall
    runtime only when no installed app requires it), rejects `type: runtime` from publishers,
    and verifies signature/hashes. Shell Library/Game Detail shows a “Requires glibc runtime”
    badge + install state; runtime entries are hidden from Store browse/Library.
13. **Out of scope (V1) and follow-ups (G6, separate sprints/ADRs):** X11/Xwayland (the big
    T3 decision; 5–8 sprints), Qt/GTK toolkit runtimes (4–8), AppImage FUSE/extract tool,
    Flatpak/Snap/bubblewrap, Steam/Proton, 32-bit multilib, `/proc` trait beyond v1,
    catalog-v2. Do not implement any of these in S174; record them in the Result/roadmap.
14. **Licensing/compliance:** runtime package + SDK glibc sysroot carry `THIRD_PARTY_NOTICES`
    and license texts; S154 checks (`tools/check-license.sh`), `docs/licensing.md`,
    `THIRD_PARTY_LICENSES/` and `make legal-info` updated; source-offer pointer in the
    runtime notices; no glibc source shipped in the image (source offered via the documented
    release/source route).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-spec` | ADR-0028 (`src/adr/ADR-0028-glibc-guest-runtime.md`), new normative contract `src/compat-runtime.md` (runtime package layout, compat root, env, versioning, security, limits), `security-model.md` §7 + `architecture.md` §14 + `game-window-contract.md` + `package-format.md` (type `runtime` + `runtime` header) + `schemas/game-manifest-v1.json` (`runtime`) + `SUMMARY.md`; this sprint/Result/roadmap (Lane X/SUMMARY/order) |
| `playos-init` | manifest `runtime` parse/validate; testable compat-root plan builder; child `unshare(CLONE_NEWNS)` + tmpfs root + bind map + `pivot_root`/`chroot`; env `HOME`/`XDG_*`/`LANG`/`TMPDIR`; runtime `home/` dir; Landlock rules for runtime guest (runtime RO, layout, home RW, legacy rules); seccomp audit note; failure/cleanup paths; `test_security` glibc-guest cases + launch builder unit tests; logs |
| `playos-refdistro` | glibc runtime Buildroot config/output (`playos_glibc_runtime_defconfig`), `scripts/build-glibc-runtime.sh` (sysroot → deterministic signed `type: runtime` `.gpk`, size budget, notices/licenses), glibc `libplayos`+SDL3 build bits, `export-sdk.sh` glibc toolchain/sysroot export (`sdk/glibc/`), `docs/licensing.md`/`THIRD_PARTY_NOTICES`/legal-info note, `check-license.sh` include |
| `playos-platform-api` | confirm/build `libplayos` for glibc (same source, glibc toolchain; `libplayos.so` + headers/pkg-config), no musl-linked symbols/ABI change; tests |
| `playos-tools` | SDK `device-glibc` profile (`build-device-glibc.sh` or `build-device.sh --libc glibc`), toolchain/sysroot wiring, templates default musl, `playos validate/publish` ELF `PT_INTERP` libc detection + `runtime` field rules (fixes TOOLS-01/05), `playos pkg` accepts `type: runtime` (owner/distribution only), docs (`docs/sdk.md`, `docs/packaging.md`, `docs/quickstart.md`), codes/checkers/SDK tests, skill references |
| `playos-marketplace` | `internal/gpk` accepts `type: runtime` + optional `runtime` header; publish path rejects `runtime` for non-allowlisted publishers; `meta.json`/`apps/{id}` expose `runtime`; runtime entries excluded from browse; store worker (Go/C) installs/verifies/removes runtime packages under `/data/runtimes/` with refcount/state; Go + Postgres tests; OpenAPI/docs/AGENTS updates; **catalog-v1 untouched** (test asserts) |
| `playos-shell` | Library/Game Detail “Requires glibc runtime” badge + install/progress/error surface for runtime dependency; runtime packages hidden from Library/Store listings; host tests (no invented store UI visuals beyond existing patterns) |
| `playos-samples` | `samples/glibc-reference` (SDL3 Wayland app with glibc `libplayos`/SDL3, manifest `runtime`, built by SDK `device-glibc`) + CI/README; keep musl default templates |
| `playos-memorymap` | `glibc-guest-runtime-roadmap.md` (roadmap page + link), AGENTS/router/nav, STATUS next-up/settled, gotchas if new traps found |
| **No changes** | `playos-compositor`, `playos-runtime` (protocol unchanged), `playos-cloud`, `playos-refdistro` kernel/defconfigs of musl image (only added script/config for the separate runtime output), `versions.lock` pins only if consumed repos change (bump at close-out) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Effort | Status |
|---|---|---|---|---|
| S174-T1 | **Operator (human):** approve ADR-0028 (musl system + sandboxed glibc guest-runtime exception), confirm runtime signing-key policy (distribution key; dev key for tests), confirm V1 scope = Wayland only / no Xwayland / no Qt-GTK / no Steam-Proton / no 32-bit, confirm runtime delivery = Store package (no rootfs embedding) + optional dev-image preinstall, confirm `home/` XDG location; record decisions | operator | 0.5 day | not started |
| S174-T2 | ADR-0028 + `playos-spec/src/compat-runtime.md` contract + spec edits: `security-model.md` §7 compat-root/allowlist, `architecture.md` §14 wording, `game-window-contract.md` runtime guests, `package-format.md` type `runtime` + `runtime` header, `game-manifest-v1.json` `runtime` field (+ schema pin/hash tests), `SUMMARY.md`; register Lane X in roadmap | `playos-spec` | 1–1.5 days | not started |
| S174-T3 | `playos-refdistro`: glibc runtime Buildroot config/output + `scripts/build-glibc-runtime.sh` (sysroot → deterministic signed `type: runtime` gpk with notices/licenses/size budget) + `export-sdk.sh` glibc toolchain/sysroot export (`sdk/glibc/`) + `check-license.sh`/`legal-info` note; glibc `libplayos` + PlayOS SDL2/SDL3 in the runtime | `playos-refdistro`, `playos-platform-api` | 3–4 days | not started |
| S174-T4 | `playos-init`: manifest `runtime` validate; compat-root plan builder (mount/bind/env table) + child `unshare(CLONE_NEWNS)`/tmpfs/bind/`pivot_root`; `HOME`/`XDG_*`/`LANG`/`TMPDIR` + `home/` dir; Landlock runtime-guest rules; seccomp audit; clear failure paths; unit tests for plan builder + `test_security` glibc-guest cases | `playos-init` | 2–3 days | not started |
| S174-T5 | `playos-tools`: SDK `device-glibc` profile (`build-device-glibc.sh`/`--libc glibc`), `playos validate/publish` ELF `PT_INTERP` libc detection + `runtime` enforcement (fixes TOOLS-01/05), `playos pkg` `type: runtime` support (distribution-only), templates stay musl, docs + codes/checkers + SDK tests | `playos-tools` | 2–3 days | not started |
| S174-T6 | `playos-marketplace`: gpk `type: runtime` + `runtime` header, publisher rejection, `meta.json`/`apps/{id}` `runtime`, runtime hidden from browse; store worker installs/verifies/removes runtime under `/data/runtimes/` with refcount/state; Go + Postgres tests; docs/OpenAPI/AGENTS; assert `catalog-v1` unchanged | `playos-marketplace` | 2–3 days | not started |
| S174-T7 | Runtime dependency provisioning + shell surface: client/worker auto-install runtime when an app requires it (Downloads progress, offline/clear error), uninstall only when unused; Library/Game Detail “Requires glibc runtime” badge/state; tests (Go/Node/host shell) | `playos-marketplace`, `playos-shell` | 1.5–2 days | not started |
| S174-T8 | `playos-samples/glibc-reference` (SDL3 Wayland app with glibc `libplayos`/SDL3, manifest `runtime`) + build/CI wiring via SDK `device-glibc`; verify lifecycle/input/overlay behaviour design; docs in sample README | `playos-samples` | 1 day | not started |
| S174-T9 | Docs/legal/skills: `docs/compat-runtime-dev.md`? (or spec + `playos-tools/docs/sdk.md`/`playos-refdistro/docs`), runtime notices/licenses + `THIRD_PARTY_LICENSES/`, `docs/licensing.md`, `AGENTS.md`/README pointers, `playos` skill/references (glibc profile, runtime requirements, limitations, raw-evdev caveat), `playos.dev` developer/publishers page later (S153/S154 style, optional note) | `playos-refdistro`, `playos-tools`, `playos-spec`, `playos-skills` | 1 day | not started |
| S174-T10 | QEMU + device evidence: dev image + runtime gpk + glibc sample → install from local store/worker (or sideload), launch from Library, first frame, overlay/OSK/SYSTEM/QUICK, background/SUSPEND/RESUME/TERMINATE, audio, controller via shim; security negatives (no host rootfs, no `/proc`, other profiles/games blocked, `no_new_privs`, `unshare` denied); record evidence/hashes and parked items | `playos-init`, `playos-refdistro` (QEMU/ROG Ally) | 1.5–2 days | not started |
| S174-T11 | Close-out: Result with evidence (build/verify hashes, size numbers, test runs, QEMU/device logs, parked items, Xwayland/Qt/Steam follow-ups), roadmap/SUMMARY/STATUS updates, Lane X entry, memorymap page/pin, `versions.lock` bumps, commit/push each repo | `playos-spec`, `playos-memorymap` | 0.5 day | not started |

**Total agent effort ≈ 15–20 days ≈ 12–18 sprints sequentially** (parallelisable: T3/T4/T5/T6;
critical path: T3 runtime → T4 init compat root → T10 evidence). T1 operator gates ADR
approval/signing policy only; coding can start on T2/T3/T4 immediately.

---

## Acceptance Criteria (exit)

1. **System still musl-only:** rootfs contains no glibc libraries/loader; no PlayOS
   component links glibc (verified by build/licence check + grep of image libs);
   `architecture.md` §14/ADR-0003 amended by ADR-0028 and `security-model.md` documents the
   compat root; `check-sprints.sh`/`mdbook build` pass.
2. **Runtime package:** `scripts/build-glibc-runtime.sh` produces a deterministic signed
   `.gpk` `type: runtime` with the Design contents (glibc, libstdc++/libgcc, glibc
   `libplayos`+PlayOS SDL2/SDL3, libasound, libwayland, libdrm, libudev, libxkbcommon, Mesa
   EGL/GLES/GL/Vulkan+RADV, fontconfig/freetype/harfbuzz, zlib/libpng, minimal `/etc`,
   notices/licenses/source offer) and a recorded size budget; `playos pkg inspect/verify`
   accepts it; signature verified by the distribution key.
3. **Manifest/gpk/metadata:** `game-manifest-v1` + `.gpk` header accept optional `runtime`;
   `playos validate`/`publish` detect ELF `PT_INTERP` and reject libc↔runtime mismatches
   (tests for glibc+no-runtime, musl+runtime, glibc+runtime OK); `meta.json`/`apps/{id}`
   expose `runtime`; `catalog-v1` is byte-unchanged (test); `gpk.go` accepts `type: runtime`
   and rejects non-allowlisted publishers; Go + Postgres tests pass.
4. **Compat root launch:** launching a manifest with `runtime` (runtime installed) creates
   the mount namespace → compat root per the Design table → Landlock (compat paths) → cred
   drop → seccomp → `exec`; `HOME`/`XDG_*`/`LANG`/`TMPDIR` + `home/` created; missing/
   mismatched runtime aborts with a clear `sup` log and non-zero exit; native musl launches
   behave exactly as before (existing init tests unchanged and green).
5. **Guest behaviour in the PlayOS session (evidence):** a glibc Wayland sample launches from
   the Library, presents via xdg-shell/EGL through `playos-compositor`, reaches
   `GAME_FOREGROUND` (first frame), overlay/OSK open, SYSTEM/QUICK are consumed by the
   compositor, `BACKGROUND` pauses (SIGSTOP), `SUSPEND`/`RESUME` and `TERMINATE` behave, audio
   plays, controller input + haptics work via the glibc `libplayos`/SDL3 shim; evidence
   recorded (QEMU and ROG Ally where available; parked items stated honestly).
6. **Sandbox negatives:** glibc guest cannot read other games/profiles, `/data/config`,
   `/data/log`, control/compositor sockets, host `/etc`/`/proc`/`/sys`, DRM primary; runtime
   `/data/runtimes` is root-owned RO; `unshare`/`setns`/`ptrace`/`userfaultfd`/`personality`
   denied; `no_new_privs` + uid 1001; `test_security` glibc-guest cases pass; no regression
   in existing `test_security`.
7. **Store distribution:** installing an app requiring `runtime` auto-provisions the runtime
   package (download → verify → `/data/runtimes/...`), progress + clear offline/error states,
   runtime hidden from Library/Store browse, uninstall keeps runtime while another app needs
   it; worker/Store tests green; shell badge/state present.
8. **SDK `device-glibc`:** `export-sdk.sh` exports glibc toolchain/sysroot; `playos build
   --profile device-glibc` builds `samples/glibc-reference`; default templates/samples stay
   musl; `playos validate` accepts it with `runtime`; docs/skills updated; SDK checks
   (`check-sdk-docs.sh`, SDK tests, `validate-templates.sh`) pass.
9. **Docs/licensing:** `compat-runtime.md` contract + `security-model.md` + `package-format`
   + manifest docs + `playos` skill updated; `THIRD_PARTY_NOTICES`/`THIRD_PARTY_LICENSES`
   include the runtime component licences + source offer; `check-license.sh` green;
   `docs/licensing.md`/legal-info note updated.
10. **Scope guard:** no X11/Xwayland, Qt/GTK, Flatpak/Snap, Steam/Proton, 32-bit, `catalog-v1`
    change, or glibc in rootfs; follow-ups recorded in Result; `versions.lock` bumped for
    consumed repos at close-out; roadmap/SUMMARY/STATUS/memory-map updated.

---

## Test Strategy

- **Unit tests:** `playos-init` compat-root plan builder (pure: bind map/env/allowlist for a
  given manifest/runtime; missing runtime; path validation), manifest `runtime` parse; Landlock
  rule builder for runtime guests; `playos-tools` ELF `PT_INTERP` detection + validate/publish
  rules + `playos pkg` `type: runtime`; `playos-marketplace` gpk header (`type: runtime`,
  `runtime` field), publish rejection matrix, `meta.json`/`apps/{id}` `runtime`, `catalog-v1`
  unchanged assertion, worker runtime install/verify/refcount state machine (Go + Postgres
  integration); schema pin/hash tests.
- **Static/CI checks:** `playos-spec` `tools/check-sprints.sh` + `mdbook build`; repo host
  tests (`ctest` for init/platform-api, Go for marketplace, Node/host for shell, SDK
  tests + `check-sdk-docs.sh` + `validate-templates.sh`, `check-license.sh`), `playos pkg
  verify` on the built runtime package, size-budget check in `build-glibc-runtime.sh`.
- **Integration (QEMU first, then ROG Ally):** install signed runtime gpk + glibc sample
  (local store/worker or sideload), launch via manifest/Library, capture: `sup` log, stderr,
  first-frame state, overlay/OSK/reserved-button behaviour, background pause, terminate,
  audio, input/haptics, security negatives; record image version, runtime version/sha256,
  kernel/Mesa versions.
- **Negative/robustness:** missing runtime, corrupt/unsigned runtime, runtime version older
  than manifest requirement, malformed compat-root path, `unshare` failure → launch fails
  cleanly with logs; musl regression suite (`ctest` all repos) unchanged.
- **No Xwayland/Qt/Steam testing** — out of scope by decision 13.

---

## Risks

| Risk | Mitigation |
|---|---|
| Compat root (mount ns/pivot) breaks the sandbox or leaks host paths | testable plan builder + Landlock after pivot on compat-root paths + `test_security` negatives + QEMU/device evidence; keep order unchanged |
| `/proc` absence breaks real apps | documented v1 limitation; decide `runtime.proc` trait later; SDK glibc sample avoids `/proc`; support path records the limitation |
| Raw-evdev glibc apps bypass reserved-button masking | SDK glibc profile links `libplayos`/SDL3 shim; unmodified apps documented community/experimental; no promise of masking |
| glibc version mismatch (symbol/GLIBC_2.xx errors) | pinned baseline runtime id in manifest, publish-time validation, install-time resolution/error message, runtime package upgrades backward-compatible |
| Runtime package size / image bloat | runtime is a Store package, not in rootfs; size budget in build script (record actual); optional dev preinstall only |
| Store/worker changes collide with `catalog-v1` strictness or publisher trust | catalog unchanged; runtime metadata via unsigned meta/apps; `type: runtime` restricted to distribution key; Go/Postgres tests |
| Security regression from extra libraries in the sandbox | runtime RO root-owned; Landlock allowlist minimal; no `/proc`/`/sys`/host `/etc`; seccomp audit; `test_security` extended; ADR/security-model review |
| Licensing (LGPL/GPL-with-exception) missed | notices + license texts + source-offer pointer in runtime package; S154 `check-license.sh`/`legal-info`; `docs/licensing.md` update |
| Scope creep (Xwayland, Qt/GTK, Steam) | decision 13 + AC10 scope guard; follow-up list recorded; separate ADRs/sprints |
| Shared repo edits conflict with active sessions | `git status` per repo first; additive changes; rebase before editing; avoid catalogue/format changes |
| Timing across 7 repos | task order + parallel lanes (T3/T4/T5/T6) with owner/coordinator; T10 evidence after T3/T4 |

---

## Result

**Closed:** YYYY-MM-DD on the sprint commits.
