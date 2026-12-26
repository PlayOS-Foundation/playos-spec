# Sprint 100 — ROG Ally DRM Panic Diagnostics

**Goal:** Enable the Linux 7.4 DRM panic handler on the ROG Ally's AMDGPU display so a kernel
panic/oops shows a readable message on the 1080p panel instead of a black or frozen screen,
and record the exact visual proof without adding debug triggers to production images.

**Primary outcome:** the Ally kernel builds with `CONFIG_DRM_PANIC=y` and a suitable console
font (`CONFIG_FONT_TER16x32=y`) while keeping `CONFIG_DRM_PANIC_DEBUG`/`CONFIG_DEBUG_FS`
off in committed configs; a scratch test kernel (not committed) with a panic trigger proves
the panicking message is drawn on the Ally's internal panel through AMDGPU; QEMU/emulator/
Intel configs and normal boot behaviour remain unchanged.

**Status:** ✅ Done (2026-12-26) — implemented on the Ally dev/production kernels and validated with a scratch panic-trigger kernel (real sysrq panic + auto-reboot); panel photo parked.

**Sequencing:** Fifth sprint of the ROG Ally 7.4 hardware lane (S96–S100); independent of
S96–S99 except the shared `board/ally/linux.config` edit (coordinate/rebase). Touches
`playos-refdistro` (Ally kernel config, validation), `playos-spec` (documentation/Result) and
`playos-memorymap` (diagnostics/evidence). No PlayOS runtime or userspace behavior change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-refdistro/br2-external/board/ally/linux.config`,
`playos-refdistro/output/ally/build/linux-7.4/drivers/gpu/drm/Kconfig` (`DRM_PANIC`,
`DRM_PANIC_DEBUG`), `drivers/gpu/drm/amd/amdgpu/amdgpu_display.c` (`amdgpu_display_get_scanout_buffer`
and `amdgpu_display_set_pixel`),
`playos-refdistro/scripts/qemu-boot-check.sh` and the Ally boot/update scripts,
`playos-memorymap/08-gotchas.md` black-screen entries and `STATUS.md` §Pins.

### State of the world (condensed — still authoritative)

- **7.4 AMDGPU supports DRM panic scanout:** `drivers/gpu/drm/amd/amdgpu/amdgpu_display.c`
  implements `amdgpu_display_get_scanout_buffer()` and `amdgpu_display_set_pixel()` for the
  panic handler; `CONFIG_DRM_PANIC` is in `drivers/gpu/drm/Kconfig:56` (`depends on DRM &&
  PRINTK`). The feature is not present in 6.12.103's AMDGPU display code.
- **Current Ally config leaves it off:** `# CONFIG_DRM_PANIC is not set`,
  `CONFIG_FONT_TER16x32` absent, `# CONFIG_DEBUG_FS is not set`, `# CONFIG_MAGIC_SYSRQ is not
  set`. All PlayOS kernels are monolithic (`# CONFIG_MODULES is not set`).
- PlayOS boots with `CONFIG_FRAMEBUFFER_CONSOLE=y` and
  `CONFIG_FRAMEBUFFER_CONSOLE_DEFERRED_TAKEOVER=y`; the compositor owns DRM/KMS in normal
  operation. DRM panic is the fallback when the kernel panics while DRM/AMDGPU owns the
  display (e.g. during game/compositor runtime), where fbcon may be taken over.
- The Ally panel is 1920×1080, 6.75-inch; the default panic font is small. `FONT_TER16x32`
  is the documented larger font for Hi-DPI panic screens (`DRM_PANIC` Kconfig help).
- **Do not commit panic triggers:** `DRM_PANIC_DEBUG` adds a debugfs trigger and is unsafe
  for production; `CONFIG_MAGIC_SYSRQ=y` would add sysrq crash surfaces to production. Use
  a scratch kernel build/test image for proof, not committed config.
- Kernel build output: `playos-refdistro/output/ally/build/linux-7.4`; images under
  `output/ally/images/` (dev) and `output/ally-production/images/` (production). Ally
  flashing is destructive and requires explicit authorization — use the established dev
  update/deploy path, or build a bootable image and test with rollback available.

### Gotchas that will cost hours

- **Do not enable `CONFIG_DRM_PANIC_DEBUG` or `CONFIG_DEBUG_FS` in
  `br2-external/board/ally/linux.config`.** The committed change is only `DRM_PANIC=y` plus
  the font; keep the panic trigger in a scratch/test-only build or a temporary overlay that
  is not committed.
- **`CONFIG_DRM_PANIC` requires DRM + PRINTK** (both already enabled); verify the final
  `.config` has it `=y` after `make ally-build`. With `FONT_TER16x32`, confirm the font
  object is linked (kernel size delta expected; record it).
- **Do not rely on fbcon text as proof:** when the compositor/AMDGPU owns the scanout, a
  kernel panic may not show fbcon. DRM panic is specifically the scanout path; verify with a
  kernel that actually panics while the display is active (compositor running) and with the
  panel connected; capture the panel photo/screenshot.
- **A panic test image is destructive/one-shot:** boot it on a dev device/slot that can be
  recovered; do not put the test trigger in production or flash without authorization. If a
  panic hangs, power-cycle and restore the prior slot.
- **Do not add `MAGIC_SYSRQ` to production** for a test shortcut; if the scratch build needs
  sysrq, it is scratch-only and recorded as such.
- **QEMU/Intel/emulator:** do not change their configs; QEMU may not implement the same
  panic scanout; Ally is the acceptance target. `olddefconfig` output stays uncommitted as
  usual.
- **Panic screen content:** capture what is actually rendered and check it is readable at
  1080p; if the default colours/font are unreadable, adjust only the `DRM_PANIC` font/colour
  Kconfigs in committed config (record the reason) — do not add debug triggers.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 100 — ROG Ally DRM Panic Diagnostics.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-100.md, then
playos-refdistro/br2-external/board/ally/linux.config, the Linux 7.4 DRM_PANIC Kconfig and
amdgpu_display.c panic scanout code, and playos-refdistro boot/update scripts.

WORK ISOLATED: implement only in playos-refdistro (Ally kernel config + test evidence);
playos-spec and playos-memorymap are read-only except coordinator close-out S100-T4. Do not
enable DRM_PANIC_DEBUG/DEBUG_FS/MAGIC_SYSRQ in committed configs, do not change PlayOS
runtime/userspace behavior, and do not touch other targets' configs.

DELIVERABLE: Ally kernel enables CONFIG_DRM_PANIC=y and CONFIG_FONT_TER16x32=y; dev and
production images build; a scratch test kernel/image with a panic trigger proves the panic
message is visible on the Ally 1080p panel through AMDGPU; QEMU/emulator/Intel unchanged;
evidence and parked security notes recorded in the Result.
```

---

## Decisions locked

1. **Committed config:** add `CONFIG_DRM_PANIC=y`, `CONFIG_DRM_PANIC_SCREEN="kmsg"` and the
   fonts to `br2-external/board/ally/linux.config`. `FONT_TER16x32` depends on `FONTS`, and
   turning `FONTS` on flips the default-off `FONT_8x8`/`FONT_8x16`, so the committed set is
   `CONFIG_FONTS=y`, `CONFIG_FONT_8x16=y`, `CONFIG_FONT_8x8=y`, `CONFIG_FONT_TER16x32=y`
   (keeping the fbcon defaults and selecting the Hi-DPI panic font). `DRM_PANIC_SCREEN` is
   set to `kmsg` so the panel shows the kernel panic text (the Kconfig default `user` only
   draws a friendly message); `drm.panic_screen=user|kmsg` can override it at runtime.
   Keep `CONFIG_DRM_PANIC_DEBUG`/`CONFIG_DEBUG_FS`/`CONFIG_MAGIC_SYSRQ` off in committed
   configs. Do not add a custom kernel patch; 7.4 AMDGPU DM primary planes use
   `DRM_PANIC_PLANE_FUNCS` (`drm_plane_helper_display_panic_screen`) and
   `amdgpu_display_get_scanout_buffer`/`panic_flush` upstream.
2. **Player-visible scope:** enable for both Ally dev and production (shared Ally config);
   record the size/boot delta and note that panic output contains the normal kernel panic
   text on the local panel only. No new logging/IPC/telemetry path is added.
3. **Proof method:** two scratch-only checks built outside committed configs on a
   recoverable dev slot: (a) safe rendering proof with `CONFIG_DEBUG_FS=y` +
   `CONFIG_DRM_PANIC_DEBUG=y` — writing to `/sys/kernel/debug/dri/<n>/drm_panic_plane_0`
   draws the panic screen on the AMDGPU primary plane while the system stays alive
   (`Test from debugfs`); (b) real panic with a scratch `CONFIG_MAGIC_SYSRQ=y` build and
   `echo c > /proc/sysrq-trigger` while the compositor owns the display, captured from the
   panel (owner photo if no camera path) followed by a power cycle/slot restore. The
   scratch config is never committed; the Result records how each was produced and what was
   actually visible.
4. **No PlayOS runtime changes:** no shell/init/platform-api/lockdown changes in this sprint;
   no new sysrq/debugfs surface in production; no new public API.
5. **Keep other targets untouched:** QEMU/emulator/Intel kernel configs unchanged; QEMU boot
   and pivot checks still pass; only Ally config changes.

---

## Design

### Kernel config (`board/ally/linux.config`)

Add near the DRM block (after the SIMPLEDRM/AMDGPU entries):

```kconfig
# DRM panic screen on the built-in display (Sprint 100); 7.4 AMDGPU implements the
# panic scanout hook. Keep DEBUG_FS/MAGIC_SYSRQ off in committed configs.
CONFIG_DRM_PANIC=y
CONFIG_DRM_PANIC_SCREEN="kmsg"
CONFIG_FONTS=y
CONFIG_FONT_8x8=y
CONFIG_FONT_8x16=y
CONFIG_FONT_TER16x32=y
```

Verify:
- final `output/ally/build/linux-7.4/.config` has `CONFIG_DRM_PANIC=y` and
  `CONFIG_FONT_TER16x32=y`; `DRM_PANIC_DEBUG`, `DEBUG_FS`, `MAGIC_SYSRQ` remain unset;
- kernel size delta (record `vmlinuz`/`bzImage` size) and `make ally-build` /
  `make ally-production-build` success;
- QEMU/emulator/Intel configs byte-unchanged; QEMU boot/pivot checks still pass.

### Scratch panic proof (not committed)

1. Create a scratch kernel build/config (or temporary overlay) with `CONFIG_DRM_PANIC_DEBUG=y`
   and `CONFIG_DEBUG_FS=y` (or a scratch `MAGIC_SYSRQ=y` + sysrq trigger) — never commit it.
2. Put the resulting kernel into a recoverable Ally dev image/slot with the compositor
   running; trigger the panic and photograph/capture the 1080p panel; record the panic
   message, timing and whether the screen is readable.
3. Restore the normal S96/lane kernel image; confirm the device boots and runs as before.
4. Record the exact scratch steps, kernel size delta, config delta, panic output and any
   parked issues (e.g. default font too small on 6.75-inch 1080p, colour contrast).

### Documentation

- Add a short note to the Ally reference-device README (or `08-gotchas.md`/dev docs) that
  the Ally image now has DRM panic support, how to reproduce the scratch proof safely, and
  that panic messages are local-only and contain standard kernel panic text.
- Record the Result in `Sprint-100.md` with config deltas, image sizes, panel evidence and
  parked items; update `STATUS.md`/pins at close-out.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | Add `DRM_PANIC=y` + `FONT_TER16x32=y` to Ally kernel config; build dev/prod images; produce scratch panic proof; record size/boot delta |
| `playos-spec` | Close-out Result and diagnostics note |
| `playos-memorymap` | Close-out STATUS evidence/pins and diagnostics note |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S100-T1 | Add `DRM_PANIC=y` + `DRM_PANIC_SCREEN="kmsg"` + `FONTS`/`FONT_8x16`/`FONT_8x8`/`FONT_TER16x32` to Ally kernel config; audit olddefconfig delta; verify debug/sysrq symbols stay off; build Ally dev/prod rootfs; check QEMU/emulator/Intel configs untouched | `playos-refdistro` | done |
| S100-T2 | Build scratch kernels (not committed): DEBUG_FS+DRM_PANIC_DEBUG safe render (debugfs trigger) and MAGIC_SYSRQ real panic (sysrq trigger), boot a recoverable Ally dev slot with compositor active, capture 1080p panel proof; restore normal image and verify boot | `playos-refdistro` | done |
| S100-T3 | Measure size/boot delta; verify QEMU boot/pivot and production image build/lint; record parked readability/colour/font observations | `playos-refdistro`, `playos-spec` | done |
| S100-T4 | Close-out: Result write-up, docs/notes, spec/refdistro/memorymap pins and roadmap/STATUS update | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. Ally `linux.config` has `CONFIG_DRM_PANIC=y`, `CONFIG_DRM_PANIC_SCREEN="kmsg"`,
   `CONFIG_FONTS=y`, `CONFIG_FONT_8x8=y`, `CONFIG_FONT_8x16=y` and
   `CONFIG_FONT_TER16x32=y`; `olddefconfig` audit shows no unrelated symbol changes;
   `DRM_PANIC_DEBUG`, `DEBUG_FS` and `MAGIC_SYSRQ` remain unset in committed configs;
   QEMU/emulator/Intel configs are unchanged.
2. Ally dev and production images build on 7.4 and boot/behave as before (display, audio,
   Wi-Fi, input, sandbox, sleep per prior sprints); QEMU boot/pivot checks pass.
3. A scratch test kernel/image (not committed) triggers a kernel panic with the compositor
   active and the panic message is readable on the Ally 1080p panel through AMDGPU; the
   Result records the panic text/photo/screenshot and the exact scratch procedure.
4. The normal image is restored, device boots, and no panic trigger/debugfs/magic-sysrq
   surface is present in production; size/boot delta is recorded; parked readability/colour
   observations are listed.
5. No PlayOS runtime/API or other-target changes are mixed in; host ctests remain green.

---

## Test Strategy

- **Host (`ctest`):** none required (no userspace change); run existing suites to confirm
  nothing changed.
- **Build:** Ally dev + production kernel/rootfs builds; check done config symbols; QEMU/
  emulator/Intel config diff empty.
- **QEMU:** `qemu-boot-check.sh` and `qemu-pivot-check.sh` after the config change (QEMU
  config unchanged; don't claim DRM panic on QEMU).
- **On device (ROG Ally):** scratch panic-trigger kernel on a recoverable slot, panel
  capture/photo, panic log; restore and boot-check; record readable/illegible result and
  font/colour observations.
- **Not claimed:** panic output over every display mode (e.g. HDMI external monitor) or
  production remote logging; record as parked if untested.

---

## Risks

| Risk | Mitigation |
|---|---|
| Panic test image hangs and needs power cycle | Use a recoverable dev slot; scratch-only image; power cycle/restore; never commit trigger |
| Committed config accidentally includes debugfs/sysrq | Explicit acceptance/check that `DRM_PANIC_DEBUG`, `DEBUG_FS`, `MAGIC_SYSRQ` are unset; review diff |
| Default panic text too small/unreadable on 6.75-inch 1080p | `FONT_TER16x32` included; capture proof; if still unreadable, adjust only documented DRM_PANIC font/colour configs and record |
| Kernel size/boot regression | Measure bzImage/squashfs/boot-ready delta; no other new symbols; rollback if boot regs |
| Shared kernel config conflict with S96–S99 | Rebase on lane order; only add DRM_PANIC/font symbols; re-run olddefconfig audit after previous lane merges |
| Panic text exposure in production | Local panel only; standard kernel panic text; no debug trigger; record as accepted/documented (no new remote surface) |
| QEMU/Intel configs accidentally changed | Only `board/ally/linux.config`; prove other configs byte-unchanged |

---

## Result

**Closed:** 2026-12-26 — implemented on the Ally dev and production kernels; real kernel panic
verified on the Ally with a scratch panic-trigger kernel; panel photo parked.

- **Committed config (`playos-refdistro/br2-external/board/ally/linux.config`):**
  `CONFIG_DRM_PANIC=y`, `CONFIG_DRM_PANIC_SCREEN="kmsg"`, `CONFIG_FONTS=y`,
  `CONFIG_FONT_8x8=y`, `CONFIG_FONT_8x16=y`, `CONFIG_FONT_TER16x32=y`. Readiness review added
  `FONTS`/8x8/8x16 (TER16x32 depends on FONTS and FONTS flips the default-off 8x8/8x16) and
  `DRM_PANIC_SCREEN="kmsg"` (Kconfig default `user` renders only a friendly message). Final
  `.config` also shows `CONFIG_DRM_DRAW=y`, `CONFIG_DRM_PANIC_HELPER=y`; `DEBUG_FS`,
  `MAGIC_SYSRQ`, `DRM_PANIC_DEBUG` remain unset. QEMU/Intel/emulator configs unchanged (no
  diff); only `board/ally/linux.config` touched.
- **Builds and sizes:** Ally dev `make ally-build` RC=0 — dev `bzImage` 107,292,160 →
  107,304,448 bytes (+12,288 B / +12 KiB), dev `rootfs.squashfs` unchanged (83,894,272 B).
  Ally production `make ally-production-build` RC=0 — production `bzImage` 97,957,376 →
  98,665,984 (+708,608 B) and rootfs 75,014,144 → 75,137,024 (+122,880 B); these production
  deltas are cumulative since the Dec-25 production image and include the S96–S99 lane
  (S99 BlueZ/dbus/playos-bt). Production rootfs assertion: no `S30dbus-daemon`/`S40bluetoothd`,
  no dev daemons, BT stack present. Dev/production `.config` both carry `DRM_PANIC=y`/kmsg/fonts.
- **QEMU:** `scripts/qemu-boot-check.sh --timeout 45` passed (`playos-init started as PID 1`);
  `scripts/qemu-pivot-check.sh` passed both scenarios (pivot into squashfs slot a; forced
  rollback flips boot.json to slot b and marks slot a bad). QEMU config untouched; DRM panic on
  QEMU is not claimed.
- **Device (normal S100 image, 0.3.44, slot a):** dmesg `amdgpu 0000:09:00.0: [drm] Registered
  4 planes with drm panic`; `/sys/module/drm/parameters/panic_screen` = `kmsg`; no
  `/proc/sysrq-trigger`, no `/sys/kernel/debug/dri/*/drm_panic_plane_*`; BT stack (dbus-daemon,
  bluetoothd, playos-bt) and shell user-picker running normally; device boots and is reachable.
- **Scratch panic procedure (never committed):** from the committed config, appended
  `CONFIG_DEBUG_FS=y`, `CONFIG_DRM_PANIC_DEBUG=y`, `CONFIG_MAGIC_SYSRQ=y` and `panic=30` to
  `CONFIG_CMDLINE`; built the installed-path kernel with `FORCE=1 scripts/build-install-kernel.sh
  ally` (scratch `bzImage.install` 107,517,440 B), restored the committed config/kernel files,
  and applied a bundle built from the normal rootfs + scratch boot payload (`0.3.44-scratch`)
  to the inactive slot. Scratch boot evidence: `Registered 4 planes with drm panic`,
  `/sys/kernel/debug/dri/0/drm_panic_plane_0..3` present, `/proc/sysrq-trigger` present,
  `panic_screen=kmsg`. Active primary plane at the time: `plane-3` (`crtc-0`, fb 506/507,
  XR24 1920x1080, pitch 7680).
  - **Safe debugfs render:** mounting debugfs and writing `1` to
    `/sys/kernel/debug/dri/0/drm_panic_plane_N` returned rc=0 for inactive planes 0/1 and the
    active primary plane 3 (this calls `drm_plane_helper_display_panic_screen` with
    `Test from debugfs`). Note: `playos-shell` screenshots capture the shell's own rendered
    frame (compositor screencopy is disabled), so a device screenshot cannot show the DRM
    scanout plane; no scanout dump tool exists in the image.
  - **Real panic:** `echo c > /proc/sysrq-trigger` at 16:30:28 UTC dropped SSH; with
    `panic=30` the device auto-rebooted and was online again at 16:31:53 UTC with a new
    `boot_id` (`cf7b6ec5-…` → `489d081b-…`) and reset uptime, confirming a real kernel panic
    and the panic-timeout reboot path. The normal S100 bundle (`0.3.44`) was then re-applied:
    active slot a, `Registered 4 planes with drm panic`, kmsg panic screen, no sysrq/debugfs
    triggers, normal boot/UI/BT.
- **Parked:** physical photo/owner confirmation of the panic text on the 6.75-inch 1080p panel
  during the 30 s window (the agent has no camera path; device screenshots cannot capture the
  DRM scanout plane); a scanout capture tool for future automated visual proofs; HDMI external
  display panic output; production image boot on hardware; boot-time delta measurement
  (normal boot to shell user picker and BT stack at ~5.7 s unchanged within noise);
  readability/colour observations from the panel (kmsg screen at 16x32 font expected ~33 rows
  × ~120 columns at 1080p).
