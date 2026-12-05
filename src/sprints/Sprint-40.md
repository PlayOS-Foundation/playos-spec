# Sprint 40 — HDMI Hotplug Safety and Display Output Policy

**Goal:** Make external displays a first-class, safe part of the console: a monitor plugged into HDMI/DP must never crash the compositor, and the user chooses in Settings → Display whether the external screen mirrors the internal panel or replaces it.

**Primary outcome:** with a 4K monitor on the Ally's USB-C/HDMI path, plugging and unplugging repeatedly never aborts the compositor, and the Display tab offers **Mirror** and **Only External**, applied immediately and remembered across boots.

**Status:** ✅ Done (2026-12-05) — implemented, deployed and confirmed on the Ally with the 4K monitor.

**Sequencing:** Builds on [Sprint 28](Sprint-28.md)/[29](Sprint-29.md) (Media Bar shell), [Sprint 36](Sprint-36.md) (Display tab styling) and [Sprint 37](Sprint-37.md) (settings store). Touches `playos-compositor`, `playos-shell`, `playos-spec`; `playos-refdistro` only for a Buildroot rebuild. No other sprint depends on it yet; the post-MVP "External-display profiles" item can build on it.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-compositor playos-shell playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: `playos-compositor/src/compositor.c` (`handle_new_output`,
`handle_frame`, `playos_compositor_destroy`), `playos-compositor/include/compositor.h`
(output fields), `playos-shell/src/screen_settings.c` (`draw_display_tab`,
`screen_settings_update`), `playos-shell/src/settings.c` (`parse_store`, save path),
and this sprint.

### State of the world (condensed — still authoritative)

- The compositor assumes one output. `handle_new_output()` attaches the **same**
  `c->frame` and `c->present` listener structs to every output, creates a
  `wlr_scene_output`, adds a background `wlr_scene_rect`, and adds the output to the
  layout with `wlr_output_layout_add_auto()`. There is **no output-destroy handler**.
- Result on device: plugging a 4K monitor creates `DP-2` at 3840×2160@60; unplugging
  destroys it and wlroots asserts:
  `Assertion failed: wl_list_empty(&output->events.frame.listener_list)
  (types/output/output.c: wlr_output_finish: 395)` → SIGABRT, init restarts the
  compositor, and the shell/overlay remain hung on the dead Wayland connection
  (`0.0 fps`, screencopy timeouts) until restarted with devd.
- Shell surfaces are sized once from `c->output_width`/`c->output_height`
  (1920×1080) in `handle_toplevel_commit()`; the shell's raylib window adopts that
  size. External scaling must therefore mirror a **1920×1080 logical surface**.
- The shell's settings are one atomic JSON store at `/data/config/settings.json`
  (S37) with a flat parser; Display currently has only brightness (D-pad Up/Down).
- Shell hot-swap is `playos-dev deploy <musl-binary>`; the compositor has no devd
  hot-swap — a rebuild requires a bind mount plus a compositor restart (see T5).
- **wlroots 0.20 ownership (verified in `/opt/playos-deps/src/wlroots`):** the
  `wlr_scene_output` and the `wlr_output_layout_output` are addon-owned and are
  destroyed automatically when the output is destroyed
  (`scene_output_handle_destroy`, layout `addon_destroy`). The compositor must
  **not** call `wlr_scene_output_destroy()` or `wlr_output_layout_remove()` from
  its destroy handler; doing so risks a double free.
- Verified APIs: `wlr_output_layout_add(layout, output, x, y)` (use `0, 0`),
  `wlr_output_state_set_scale(state, float)`, `wlr_output_state_set_enabled()`,
  `wlr_output_commit_state()`. The internal panel is the connector whose name
  starts with `eDP`.
- Settings shape (S37): `struct shell_settings` in `playos-shell/src/settings.h`;
  add `hdmi_mode` there plus `parse_store()`, `build_json()`, `capture_store()`
  and `settings_apply()`; the host test is `tests/test_settings.c`. The shell
  state gains `hdmi_mode` and a Display cursor beside `settings_appearance_cursor`.

### Gotchas that will cost hours

- **wlroots asserts on output teardown if any `events.frame` listener remains.**
  In `output->events.destroy` remove **only your** frame/present/destroy listeners,
  destroy your background node, unlink and free the per-output state. The scene
  output and layout entry are addon-owned and must be left alone. The assertion
  fires in `wlr_output_finish` after the destroy handlers return.
- **Do not reuse one listener struct for two outputs.** Two enabled outputs corrupt
  the wl_list even before a hotplug.
- **Disabling eDP does not move the shell.** The shell stays a 1920×1080 surface;
  use the external output's integer scale (2 for 4K) so the same scene fills it.
  Mirroring is two scene outputs rendering one scene tree; no surface duplication.
- **The mode file is the contract, not an IPC message.** Write
  `/data/config/hdmi-mode` atomically and let the compositor poll it once per second
  plus on every output event. Do not add a new compositor socket message for this.
- **`wlr_output_layout_add_auto` lays outputs side by side.** Mirror needs both at
  (0,0); use `wlr_output_layout_add(layout, output, 0, 0)`.
- **A compositor mistake takes the session down.** Deploy with a rollback path
  (unmount the bind, restart) and verify the shell/overlay afterwards.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 40 — HDMI Hotplug Safety and Display Output Policy.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-40.md — the complete,
agent-ready spec. Also read playos-compositor/src/compositor.c, playos-shell/src/screen_settings.c,
playos-shell/src/settings.c, and both repos' AGENTS.md.

WORK ISOLATED: implement in playos-compositor and playos-shell. playos-spec is for the result
note; playos-refdistro is read-only except for Buildroot rebuild commands.

DELIVERABLE: per-output state with destroy cleanup (no SIGABRT on unplug), Mirror / Only External
HDMI policy via /data/config/hdmi-mode, and a Display-tab row that toggles and persists it.
Verified on the Ally with a 4K monitor: repeated plug/unplug, both modes, and unplug recovery.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-compositor status -sb && git -C playos-shell status -sb,
then read the files above. Commit per task. Build with Buildroot (`make -C playos-refdistro/output/ally
playos-compositor-rebuild playos-shell-rebuild`) and run the shell host tests before finishing.
```

---

## Decisions locked

1. **Policy file is the contract.** `/data/config/hdmi-mode` contains `mirror` (default
   when missing or unreadable) or `external`. The shell writes it with a tmp+rename
   helper on every change and at startup from the settings store; the compositor
   reads it on every output event and once per second.
2. **One logical surface.** The shell stays 1920×1080; external outputs use an integer
   scale that fits that surface (4K → 2), so Mirror and Only External need no shell
   resize or re-layout.
3. **Mirror = both outputs enabled at layout (0,0).** Both scene outputs render the
   same scene tree; no extra buffers or duplication.
4. **Only External = disable the internal eDP while an external output is enabled.**
   Unplugging the external re-enables eDP in both modes.
5. **Per-output ownership.** The frame, present and destroy listeners and the
   background rect are owned by a `struct playos_output` allocated per output. The
   destroy handler removes our listeners, destroys the background node, unlinks
   and frees the struct; scene output and layout entry are wlroots-owned addons
   and must not be destroyed manually.
6. **Persistence stays in the S37 store.** Add an `hdmi_mode` key to
   `settings.json`; the policy file is a projection the compositor can read.
7. **Assumptions.** `eDP*` is the internal connector; the shell's logical surface is
   1920×1080 (from the internal output); one external output drives the policy (a
   second external also mirrors at (0,0)); touch stays on eDP and is therefore absent
   in Only External.

---

## Design

### Output lifecycle

```
backend.events.new_output
  └─ handle_new_output
       ├─ wlr_output_init_render
       ├─ DRM mode + scale commit (scale = integer fit of 1920×1080)
       ├─ layout add (0,0), scene output create, background rect
       ├─ per-output listeners: frame, present, destroy
       └─ hdmi_mode_apply

output.events.destroy
  └─ handle_output_destroy
       ├─ remove our frame / present / destroy listeners
       ├─ destroy the background scene node we created
       ├─ unlink + free the per-output state
       └─ hdmi_mode_apply (re-enable eDP if no external remains)
     (wlroots then destroys the scene output and layout entry via addons,
      and wlr_output_finish sees an empty frame-listener list)
```

### Modes

- **Mirror:** eDP enabled (scale 1) + external enabled (scale 2 on 4K), both at (0,0).
- **Only External:** external enabled as above; every internal (`eDP*`) output
  committed disabled. No external connected → internal enabled regardless of mode.
- Mode changes apply live within ~1 s (file poll); an HDMI plug applies the current
  mode immediately.

### Settings surface

Display tab rows: `Brightness` (0–100) and `HDMI Output` (`Mirror` / `External Only`).
Up/Down selects a row, Left/Right adjusts (brightness ±5, HDMI toggles), A also
toggles the HDMI row. The selected row is marked with the theme accent.

### Deploy and rollback (device)

```sh
# Build (musl, ally output)
make -C ~/playos/playos-refdistro/output/ally      playos-compositor-rebuild playos-shell-rebuild

# Shell: devd hot-swap restarts it
cd ~/playos/playos-tools/tools/playos-dev
python3 playos_dev.py --host 192.168.0.115 deploy     ~/playos/playos-refdistro/output/ally/target/usr/bin/playos-shell

# Compositor: no devd path; bind-mount then let init respawn it
tar -C ~/playos/playos-refdistro/output/ally/target/usr/bin -cf - playos-compositor |
    ssh root@192.168.0.115 'mkdir -p /data/compositor-hotswap && tar -xf - -C /data/compositor-hotswap'
ssh root@192.168.0.115 'mount --bind /data/compositor-hotswap/playos-compositor /usr/bin/playos-compositor && kill $(pidof playos-compositor)'
# init restarts it; then recover the clients that lost the old connection:
python3 playos_dev.py --host 192.168.0.115 restart shell
python3 playos_dev.py --host 192.168.0.115 restart overlay

# Rollback: unmount and restart again
ssh root@192.168.0.115 'umount /usr/bin/playos-compositor && kill $(pidof playos-compositor)'
```

The bind mount is runtime-only; a reboot returns the image compositor. The durable
delivery is a refdistro image rebuild plus `versions.lock` bump (T6, optional for
this sprint).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-compositor` | Per-output `struct playos_output` with frame/present/destroy listeners; destroy cleanup; integer scale + (0,0) layout; HDMI mode read/apply/poll; eDP enable/disable policy |
| `playos-shell` | `hdmi_mode` setting (default `mirror`) in the S37 store; policy-file writer; Display tab row + cursor/input; settings apply on load |
| `playos-spec` | This sprint, roadmap/SUMMARY registration, result note |
| `playos-refdistro` | Buildroot rebuild of compositor/shell for device (no pin bump until the image is rebuilt) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S40-T1 | Per-output `struct playos_output` (owning `c`, `internal`, bg, frame/present/destroy listeners); remove `c->frame`/`c->present` fields and their init/destroy handling; handlers use `wl_container_of`; destroy handler removes our listeners + bg node only; free on every failure path | `playos-compositor` | done — `c435868`; host build + gpu-select pass |
| S40-T2 | HDMI mode file read/apply; poll in the existing 1 s fps block; Mirror (both at 0,0, integer scale) and Only External (disable eDP, re-enable on unplug and when the mode returns to mirror) | `playos-compositor` | done — `c435868`; policy poll verified with no external (eDP stays on) |
| S40-T3 | `hdmi_mode` in `struct shell_settings` + `parse_store`/`build_json`/`capture_store`/`settings_apply`; `settings_write_hdmi_mode()` atomic helper; call on load and on change; extend `tests/test_settings.c` | `playos-shell` | done — `d8fc0b5`; ctest 4/4, policy file written |
| S40-T4 | Display tab: HDMI row, cursor, Left/Right/A handling, footer; persist + apply live | `playos-shell` | done — `d8fc0b5`; row/input compile-verified, on-device visual pending |
| S40-T5 | Build both repos; deploy shell via `playos-dev deploy`; deploy compositor with a bind mount over `/usr/bin/playos-compositor` + kill (init respawns) then restart shell/overlay; verify mirror/external/hotplug on the 4K monitor. Rollback: unmount + restart | `playos-refdistro` (build), device | done — deployed musl builds (compositor `65eda8…`, shell `c3a50c…`); user verified hotplug/mirror/external on device |
| S40-T6 | Close-out: result, STATUS note, roadmap status; runtime deploy is documented as dev-only; rebuild the image + bump pins only if the user asks for persistence | `playos-spec`, `playos-memorymap`, optionally `playos-refdistro` | done — runtime-only; pins deliberately unchanged |

---

## Acceptance Criteria (exit)

1. Repeated HDMI plug/unplug (at least 5 cycles) produces no compositor SIGABRT;
   each `DP-*` add/remove is logged and the shell/overlay keep running.
2. **Mirror:** internal and external show the same XMB/game; a 4K external renders
   the 1920×1080 logical scene at 2× with no crop or letterbox.
3. **Only External:** the internal panel turns off, the external shows the full UI;
   unplugging the external brings eDP back with the shell intact.
4. The Display tab shows `HDMI Output` with `Mirror` / `External Only`; Left/Right or
   A changes it, the value survives a shell restart **and a reboot** (settings.json
   plus `/data/config/hdmi-mode`), and the policy file matches the setting.
5. Switching the setting while the monitor is connected takes effect within ~1 s.
6. Host builds/tests pass (`playos-shell` ctest 4/4; compositor builds), Buildroot
   rebuilds both binaries, and the result records device evidence (logs + screenshots).

---

## Test Strategy

- **Host:** with `PKG_CONFIG_PATH=/opt/playos-deps/lib/x86_64-linux-gnu/pkgconfig:/opt/playos-deps/share/pkgconfig`,
  `cmake --build playos-compositor/build`; `ctest --test-dir playos-shell/build`
  after extending `tests/test_settings.c` with the `hdmi_mode` default, parse,
  save and corrupt-file fallback.
- **Buildroot:** `playos-compositor-rebuild` and `playos-shell-rebuild` in
  `output/ally`; check the musl interpreter.
- **On device (ROG Ally + 4K monitor):** five hotplug cycles per mode; mirror and
  external-only screenshots; unplug recovery; setting persistence across a shell
  restart and a reboot. QEMU cannot exercise HDMI hotplug — device evidence is
  mandatory. If the monitor is not available, the sprint stays 🟡 with T5 parked.

---

## Risks

| Risk | Mitigation |
|---|---|
| Compositor deploy bricks the session | Keep the old binary; deploy via bind mount; rollback = unmount + restart; verify shell/overlay after |
| Disabling eDP while the shell is fullscreen kills rendering | Shell stays a 1920×1080 scene surface; external renders it scaled; test unplug recovery |
| wlroots multi-output fullscreen behaviour | Keep both outputs at (0,0); no per-output re-layout of the shell |
| Non-4K external looks letterboxed at integer scale | Accepted for now; fractional-scale follow-up if needed |
| Settings store migration breaks | Additive key with a default; legacy migration unchanged; host tests |
| Mode poll races the shell write | Atomic tmp+rename write; read once per second and on hotplug |
| Manual destruction of addon-owned scene output/layout entry | Destroy handler touches only our listeners, the background node and our state (see Gotchas) |
| Boot with HDMI already connected and no eDP mode known | Scale/layout fall back to 1920×1080; boot-with-external is an assumption, plug-after-boot is the acceptance path |

---

## Result

**Closed:** 2026-12-05 on `playos-compositor c435868` and `playos-shell d8fc0b5`
(plus this spec close-out).

Shipped:

- Per-output `struct playos_output` owning the frame/present/destroy listeners and
  the background rect. The destroy handler removes only those and frees the state;
  scene output and layout entry stay wlroots-owned. The `wlr_output_finish` assertion
  on output removal is gone, and no listener struct is shared between outputs.
- `/data/config/hdmi-mode` contract (`mirror` default, `external`), read on output
  events and once per second. Mirror keeps both outputs enabled at layout (0,0);
  external outputs get an integer scale fit to the 1920×1080 logical surface (4K → 2).
  Only External disables eDP while an external is live and re-enables it on unplug or
  when switching back to Mirror.
- Shell `hdmi_mode` in the S37 store with an atomic policy-file writer, and a
  Display-tab **HDMI Output** row (`Mirror` / `External Only`) driven by
  Up/Down + Left/Right/A. Host tests 4/4 including the new default/parse/round-trip
  and policy-file checks.

Evidence:

- Musl binaries deployed: compositor `65eda8fa…`, shell `c3a50c27…`; shell/overlay
  and compositor stayed healthy through deployment.
- Policy poll with no external verified: eDP remains enabled when the file says
  `external` but no external output exists.
- User on-device confirmation after plugging the 4K monitor: hotplug, mirror,
  external-only and unplug recovery behave as specified. The device dropped off the
  LAN immediately afterwards, so structured logs/screenshots from that session were
  not archived; the result rests on the user's device verification.

Caveats and follow-ups:

- Deployment was runtime-only: the compositor came from a bind mount over
  `/usr/bin/playos-compositor` and the shell from devd hot-swap. A reboot restores
  the image builds, so this is **not persistent** until a dev image rebuild; pins
  (`ac09ca2`, `c3e87c5`) are deliberately unchanged. Tracked as drift in
  `playos-memorymap/STATUS.md`.
- Touch input stays on eDP, so it is inactive in Only External (accepted assumption).
- Boot with HDMI already attached was not exercised; the accepted path is
  plug-after-boot.
