# Sprint 60 — PlayOS Shell and Login Visual/Interaction Polish (XMB-inspired)

**Goal:** Give the existing PlayOS Shell and Login/user-picker a cohesive, premium
XMB-inspired visual and interaction system — deep blue animated wave backdrop, frosted-glass
surfaces, crisp cyan accents, top status HUD, bottom controller-hint bar, vertical category
rail, profile cards and a hero game-detail screen — while keeping the **PlayOS** brand, every
existing feature, setting, flow and data field, and the shell's idle/power policy unchanged.
New capabilities suggested by the concept images (auto-login, linked accounts, third-party
launchers, emulator/platform albums, last-active metadata) are explicitly out of scope for a
later sprint.

**Primary outcome:** On the ROG Ally at 1080p, Home/Library, Game Detail, the Login/user
picker, Settings, Network, System, Power, Time, About, Gallery, Recovery and Installer share
one polished PlayOS visual language using the final icon set (with procedural fallback),
controller navigation is smooth and responsive, the top HUD shows only real available data,
all existing shell features still work, host tests pass, and the shell still idles at ~8 fps
with no continuous full-rate rendering.

**Status:** 🟡 Implemented (2026-12-18) — verification pass complete: host 10/10, Ally
core + theme/accent/fallback/flows and dev/prod images verified; parked: physical
controller/touch + human aesthetic sign-off, Recovery/Installer no-GL hardware case, QEMU
boot smoke, strict interaction p95 <16.7 ms (measured 19.4 ms).

**Sequencing:** Post-Lane-E shell polish; depends on the completed shell work (S28–S29 Media
Bar, S21 profiles, S32–S38 interaction/info/robustness/theme/settings/gallery, S33 detail
metadata, S35 library groups, S47/S49 clock/time zone, S54 raylib shader compatibility) and
S59 close-out. Touches `playos-shell` (UI/render/assets/tests), `playos-refdistro` (package/
image verification only), `playos-spec` (this sprint + docs notes) and `playos-memorymap`
(close-out). No changes to `playos-platform-api`, `playos-compositor`, `playos-init`,
`playos-runtime`, `playos-samples` or graphics stacks. The user-provided reference images are
mood/direction only (`/tmp/PlayOs/xmb-concept-0..3.jpg`), not assets to copy or ship.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd /home/nikmes/playos && for d in playos-shell playos-refdistro playos-spec playos-memorymap; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order: this sprint, the four concept images in `/tmp/PlayOs/`,
`playos-shell/AGENTS.md`, `playos-shell/src/{main.c,media_bar.c,media_bar_background.c,
media_bar_theme.c,screen_users.c,screen_home.c,screen_game_detail.c,render_util.c}`,
`playos-shell/include/shell.h`, `playos-shell/CMakeLists.txt`,
`playos-shell/assets/`, `playos-tools/docs/graphics.md` (if present),
`playos-memorymap/STATUS.md` and the relevant `Sprint-21/28/29/32–38` docs.

### State of the world (verified 2026-12-18 — treat as authoritative)

- **Shell/toolchain:** `playos-shell` is Raylib 6.0 via `PLATFORM_PLAYOS`
  (EGL/GLES3, 1920×1080, controller-first, direct evdev input, reserved SYSTEM/QUICK_MENU
  handled in shell/compositor). One global state struct `struct playos_shell` (`include/shell.h`).
  Host tests: 7 ctest suites (`library_view theme timezone settings gallery update_flow
  shader_compat`) with `-DBUILD_TESTS=ON`; shell package is `playos-shell.mk`; CMake installs
  the binary to `bin/` and `assets/` to `/usr/share/playos-shell/assets` (patterns
  `*.bmp`, `*.ttf`, `*.png`, `LICENSE`, `LICENSE-*.txt` — add `*.svg`/license patterns if
  SVG sources are installed).
- **Current visual system:** `media_bar_theme.c` has five themes (`blue`, `dark`,
  `high-contrast`, `oled`, `midnight`) with accent choices (`auto/blue/teal/amber/violet`),
  and a semantic `struct media_bar_theme` (bg/text/dim/accent/focus colours).
  `media_bar_background.c` is a **clean vertical gradient** — waves/sparkles were removed in
  S36. `media_bar.c` is a horizontal category strip near `y≈34%` (`MB_CATEGORY_PITCH_FRAC
  0.16`, `MB_CATEGORY_BASELINE_FRAC 0.34`, 5 categories Games/Settings/Network/System/Power)
  with a vertical item column at right (`MB_ITEM_*` fractions) and eased offsets. Hints are
  plain text at bottom (`draw_category_hint`, `h*0.90`); items are rows of text + game art.
  `screen_game_detail.c` already has title/version/description/playtime/last-played/size and
  actions A launch, Y favourite, B back. `screen_users.c` is the S21 circular tile picker
  (4×2/8-per-page, eased `g.pos`, profile colours, Manage/Rename/Recolour/Delete, OSK naming,
  START power modal Rest/Restart/Turn Off); hints at `h*0.885`. Only profile fields are
  `id/name/color/created_at` + active id (there is **no** last-active timestamp, auto-login or
  linked-service data).
- **Typography (current — must change for this sprint):** `render_font_init()` loads
  **Silkscreen-Regular/Bold** from `/usr/share/playos-shell/assets/` then `assets/`
  (pixel font; `assets/` also holds PressStart2P/VT323, unused by the shell UI). `ui_metrics.c`
  hardcodes Silkscreen's quantizer: `render_font_size(scale) = nearest of {16,24,32,48,96} to
  scale*7`, `render_font_spacing(size) = max(1, size/16)`; `test_theme.c` asserts these exact
  values. `render_draw_text_gradient` also hardcodes `scale*7` and `spacing=scale`. There is
  no text-clipping/ellipsis helper. The concept screenshots use a modern light sans, so this
  sprint adds an OFL sans font (Decision 11) and revises metrics + tests explicitly.
- **Other screens (current):** `SCREEN_*` = HOME (Media Bar), GAME_DETAIL, SETTINGS (5 tabs),
  ABOUT, TIME, GALLERY, RECOVERY, INSTALLER, USERS. Network/System/Power are **categories
  inside HOME**, not separate screens. Recovery/Installer are rail-less scenes with their own
  simple draw paths; they must stay shader-free/basic-primitive safe for the no-GL path.
- **Status bar:** drawn in `main.c:shell_status_bar_draw` at the **bottom** (`h*0.06`);
  modes `Off/Compact/Full` persisted as `status_bar_mode` (`SHELL_STATUS_BAR_*`). It currently
  renders battery glyph/percent, thermal state, performance-profile name, Wi-Fi SSID, clock
  and date, temperatures and signed-in user with a width-based drop order. Data sources:
  cached `s->power_info` (`playos_power_get_info`: battery, power_state, thermal_state,
  active_profile, cpu/gpu temps), `net_state()`/`net_ssid()`, shell clock helpers, and
  `playos_display_get_info()` (`PlayOSDisplayInfo`: width/height/refresh_rate/scale/hdr —
  available in the frozen Platform API; shell currently sets output dimensions itself).
- **Assets/icons:** `assets/media_bar/icons/` holds five 256×256 Lucide PNGs
  (`gamepad-2 settings wifi sliders power`) + `LICENSE` (ISC). `media_bar_theme.c` loads
  `/usr/share/playos-shell/assets/media_bar/icons/<name>.png` then repo-relative
  `assets/media_bar/icons/<name>.png`; missing files fall back to self-drawn procedural glyphs
  in `media_bar_category_icon()`. Fonts are in `assets/fonts` + `assets/*.ttf`;
  `assets/bg-concept.png` is legacy/unused. `render_util.c` provides rectangle/gradient/text/
  circle/scissor helpers plus a gradient-text shader; UI dimensions use fractions of screen
  and `dpi_scale`. `CMakeLists.txt` installs assets matching only
  `*.bmp *.ttf *.png LICENSE LICENSE-*.txt` (SVG/README patterns must be added if installed).
- **Idle/perf policy (do not break):** shell redraws at full rate only while busy/animating
  (`media_bar_busy`, `screen_change_until`, input activity) and settles near `PLAYOS_IDLE_FPS`
  (~8 fps) when idle; S14 P4. `reduce_motion` (persisted setting) disables easing/scale
  animation. Navigation is controller-only (B back, A select); touch hit-testing exists on
  Media Bar/users; no hardcoded pixel sizes; C99, `-Wall -Wextra`, no new warnings.
- **Reference direction (`/tmp/PlayOs/xmb-concept-0..3.jpg`):** deep navy/blue gradient with
  flowing XMB wave ribbons/glow, frosted glass cards, crisp light type, cyan accents, top
  status strip (`time · network · battery · power · refresh`), bottom controller-hint bar
  with coloured button badges. Concept 0: PlayOS user picker cards (Create New User, profile
  card, Guest; Sign in / Profile Options / Power). Concept 1: vertical left icon/category
  rail with right content. Concept 2/3: library albums/grid and hero game detail. Use only
  the visual language; keep PlayOS branding and current features.
- **Recent device state:** Ally runs the rebuilt dev image from S59 (active slot a, system
  `libraylib.so.600` + `libraylib-gl43.so.600`, raw WSI samples); `playos-dev` works over
  SSH, `gfx_capability` PASS; use `playos-dev shot/stream/bench/logs` for evidence.
  `playos-tools/sdk/scripts/build-device.sh` / `build-emulator.sh` work for host/device
  builds; QEMU/emulator image exists for smoke.

### Gotchas that will cost hours

- **Keep idle power:** do not animate the new XMB wave background continuously at 60 fps.
  Animate only during explicit busy windows (input, screen transition, modal), keep
  `media_bar_busy()`/`screen_change_until` semantics, and settle to a static background frame
  under reduce-motion and idle. Verify idle ~8 fps and no CPU regression (bench + compositor
  logs). A continuously busy shell will fail acceptance even if it looks good.
- **S36 deliberately removed waves/sparkles.** Reintroducing waves is the point of this
  sprint, but keep all five themes usable: `high-contrast` and `oled` must stay readable and
  economical (subdue/omit decorative waves there), and palette/accent changes must recolor
  the waves/glass/HUD. Add a theme test rather than hardcoding one blue.
- **No new features or fake data.** Do not add auto-login, “last active”, linked
  Steam/EmuDeck/Xbox/Game Pass labels, platform albums/emulators, launchers, new categories,
  new Settings rows/keys, or new platform APIs. Draw only real data: profile name/colour/id,
  active profile, session state (`profile_signed_in`), existing game metadata/playtime/
  last-played (already available), battery/thermal/profile/network/clock/display refresh.
  `created_at` is not “last active”; omit absent fields rather than inventing values.
- **Keep 5 categories and existing actions.** Categories remain Games, Settings, Network,
  System, Power. Do not rename/reorder item actions or remove rows. Game detail keeps A
  launch, Y favourite, B back (terminate if running); profiles keep A sign-in, X manage,
  B back from switch, L1/R1 browse, START power, OSK naming, Guest/Add User, colour picker,
  delete-with-data choice. Keep Settings keys/flows (`theme`, accent, `status_bar_mode`,
  reduce-motion, ui-sounds, brightness, etc.) unchanged.
- **Navigation remap must be complete and consistent.** Vertical rail → D-pad/left-stick
  Up/Down switches category, Left/Right moves item (L1/R1 still category prev/next; A select;
  B back; SELECT still opens Games search; touch hit regions must be recalculated for the new
  geometry; share/repeat/stick thresholds and debounce preserved). Keyboard dev shortcuts and
  shell tests that depend on library state must keep working.
- **Status bar move to top:** reserve a top safe area on every screen (including modals,
  OSK, Recovery/Installer) so nothing overlaps; honor `status_bar_mode` `Off/Compact/Full`.
  Choose only real fields: full mode shows PlayOS wordmark + clock/date, network state,
  battery %, performance-profile name, refresh rate (from `playos_display_get_info()` only
  when it succeeds and refresh_rate > 0), signed-in user, and a thermal warning chip when
  thermal state is `WARM/HOT/CRITICAL`; compact mode keeps clock/battery/network; off hides
  all. Do **not** invent wattage (`15W`) — show the profile name (`Balanced`/`Performance`/
  `Power Save`) unless an API later exposes watts. Keep temperatures available in
  Settings/System/Power/About (or retain as secondary full-mode text if space permits) so no
  data disappears. Keep the clock/time-zone helpers and battery glyph logic.
- **Icons and fallback:** final icons must be monochrome white-on-transparent 256×256 PNGs
  (tinted at draw time by active theme/accent), with editable SVG sources, a `LICENSE`/
  attribution file, and a complete procedural fallback for every icon (including user/action
  glyphs). Load `/usr/share/playos-shell/assets/xmb/icons/...` then repo-relative
  `assets/xmb/icons/...`; if missing, never draw a blank/placeholder box — use the procedural
  glyph. CMake install currently matches only `*.bmp/*.ttf/*.png/LICENSE*/LICENSE-*.txt`;
  include any new patterns if SVG/README/licence files are installed, then verify the
  packaged rootfs contains all icons (`unsquashfs -ll`/target path).
- **No Sony/branded assets, no third-party marks.** The reference images are inspiration;
  do not copy the XMB logo/wave art or Sony iconography, and do not ship Steam/EmuDeck/
  Xbox/Game Pass names/icons. Final icon set must be original PlayOS artwork (license
  file included) and PlayOS wordmark/branding stays everywhere (no `OpenXMB // ROG ALLY`
  banner; optional `ROG Ally` hardware label only via real system data if desired).
- **Text/layout robustness:** all dimensions fractions of screen + `dpi_scale` (not fixed
  pixels); handle long game/profile/user strings by truncation/ellipsis (no overflow);
  verify 1920×1080 and at least a smaller host window (`PLAYOS_DEBUG_SCREEN`/desktop-like
  dimensions if practical); keep fonts/rendering fallback if assets missing; no dynamic
  allocation in render loop; one global mutable state struct.
- **Typography is not a drop-in font swap.** `ui_metrics.c` and `test_theme.c` encode
  Silkscreen's pixel grid (`scale*7`, `{16,24,32,48,96}`, `size/16` spacing), and
  `render_draw_text_gradient` duplicates the `scale*7` math. Replacing the TTF without
  updating `ui_metrics.c`, the gradient helper and `test_theme.c` leaves mis-sized text and
  failing tests. Use the exact mapping in Decision 11; keep Silkscreen/VT323/PressStart2P
  files in `assets/` as fallback, and verify the new sans loads from both installed and
  repo-relative paths. Text in the current shell has no width clip helper — add one and use
  it wherever game/user/SSID/description strings are drawn.
- **Screenshot/compare verification needs real assets installed:** package rebuilds may ship
  stale assets/binaries (AGENTS G-006/G-030; use `playos-shell-rebuild`/`playos-shell-dirclean`
  + verify files inside `rootfs.squashfs` and on the Ally). Host runs load repo-relative
  assets; device runs load `/usr/share/playos-shell/assets/` — verify both paths. Use the
  existing `playos-dev` shot/stream/bench/logs and recipe 13/17; current Ally shell image is
  the S59 dev image (`dev` metadata), so rebuild/deploy via `playos-dev deploy`/hot-swap or
  image rebuild before device screenshots.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 60 — PlayOS Shell and Login Visual/Interaction Polish
(XMB-inspired).

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-60.md — the complete,
agent-ready spec. Also read the reference concept images in /tmp/PlayOs/ (mood only),
playos-shell/AGENTS.md, and the shell sources (main.c, media_bar.c, media_bar_background.c,
media_bar_theme.c, screen_users.c, screen_game_detail.c, render_util.c, CMakeLists.txt,
assets/).

WORK ISOLATED: implement only in playos-shell (UI/render assets/tests), plus spec/memory-map
close-out and refdistro verification. Do not change platform-api, compositor, init, runtime,
samples, or add new features/categories/launchers/accounts. Keep PlayOS branding; keep only
real available data. Close-out task S60-T7 is coordinator-owned — do NOT do it.

DELIVERABLE: cohesive XMB-inspired visual system (procedural themed wave background,
frosted glass, cyan accents, top status HUD, bottom controller-hint bar, vertical category
rail, profile-card login picker, hero game detail and consistent restyle of all shell
screens) using the final original PlayOS icon set (SVG+PNG+license) with procedural fallback;
all existing behavior/settings/flows unchanged; 1080p 60fps interactions, reduce-motion
static, idle ~8fps preserved; host tests and Ally screenshot/perf/flow evidence.

FIRST ACTIONS: cd /home/nikmes/playos && git -C playos-shell status -sb && git -C playos-shell
log --oneline -3; run host build+tests, inspect the current visuals via screenshots/logs.
Commit per task. Verify every surface/theme/reduce-motion/status mode on the Ally and record
shots/logs; run check-sprints.sh/mdbook/check-map before finishing.
```

---

## Decisions locked

1. **Brand and direction:** keep the **PlayOS** brand/wordmark everywhere; adopt the concept
   images' visual language (deep navy/blue XMB-style flowing wave ribbons + soft glow,
   frosted translucent glass cards, crisp light typography, cyan focus accents, top status
   strip, bottom coloured-controller-badge hint bar) but not Sony/XMB or third-party
   branding/assets. Reference images are local mood boards only.
2. **Scope is visual/interaction polish only.** Keep the existing five categories, every
   existing action/menu/setting/analytics-free flow and data model. Explicitly deferred to a
   separate future sprint: auto-login, linked accounts/services, “last active” metadata,
   platform/emulator album grouping, third-party launcher integrations, new categories,
   new settings keys, new platform APIs. Do not stub or fake any deferred feature.
3. **Home/Library layout & input:** replace the horizontal category rail + vertical item
   column with a left **vertical icon/label rail** and a right content area (horizontal cards/
   tiles/shelves) using the existing 5 categories and existing Games groups/search/favorites.
   Navigation: D-pad/left-stick **Up/Down** moves category (wrapping as today), **Left/Right**
   moves item; L1/R1 previous/next category; A select; B back; SELECT Game search unchanged;
   touch hit-testing recalculated; repeat delay/rate (0.30 s/0.09 s), stick threshold (0.60)
   and reduce-motion preserved. **Games mapping:** flatten `library.rows` to game rows only
   (`library_view_step_game_row` / `library_view_first_game_row`); group headers
   (Favorites/Recently Played/All Games) render as non-selectable section labels/dividers in
   the horizontal shelf and are skipped by navigation, exactly as they are today. Existing
   filter/search/favorites and `test_library_view` semantics stay unchanged. Other categories
   keep their existing item lists/actions as horizontal cards; Settings/Network/System/Power
   behavior and modals are unchanged. Stick Y = category, stick X = item (inverted from the
   current horizontal rail). On the standalone Settings screen, existing Up/Down row
   navigation remains.
4. **Animated background policy:** implement a procedural, theme-driven XMB-inspired wave/
   glow backdrop (no external texture dependency) that animates only during busy/input/
   transition windows and settles to a static frame when idle; `reduce_motion=1` forces a
   static frame; `high-contrast`/`oled` themes keep restrained/disabled decoration and
   readable contrast. Must preserve idle ~8 fps and no continuous full-rate redraw.
5. **Login/user picker redesign:** restyle `screen_users.c` as XMB-inspired profile cards
   with PlayOS header/top HUD/bottom hints; restyle Manage/Recolour/Delete/OSK/Add User/Power
   confirm modals consistently. **Card order is fixed:** `Create New User` first, then
   existing local users in the existing picker order, then `Guest` last (matches the concept
   and current S21 picker semantics). Horizontal carousel, Left/Right moves card with wrap,
   L1/R1 keeps the existing paging/jump behavior, A signs in / opens Add User, X opens Manage
   on an existing user (unchanged rule: Guest/Add User cannot be managed), START opens Power
   (Rest Mode/Restart/Turn Off confirm), B back only in switch mode, touch unchanged in
   behavior. Cards show avatar initial on profile colour, name, and **only real fields**:
   "Active profile" marker for the active id, "Signed in" / "Switch user" state from
   `profile_signed_in`, Guest description from existing Guest semantics, and `created_at`
   only if already displayed elsewhere (never label it "last active"). Keep S21 behavior/
   data exactly: no auto-login, linked services, or last-active fields.
6. **All shell surfaces share the system:** Home/Library, Game Detail (hero layout using
   existing title/version/description/playtime/last-played/size/favourite/actions), Settings,
   Network, System, Power, Time, About, Gallery, Recovery and Installer all use the same
   tokens/background/header/glass/hint bar/HUD; behavior and layout content stay unchanged.
   Recovery/Installer remain rail-less and usable with no-GL path (must not regress F3).
7. **Top status HUD (chosen fields):** move the status bar to a translucent top strip with a
   top safe area on every screen; preserve `status_bar_mode` `Off/Compact/Full`:
   - Full: PlayOS wordmark; clock (time; date where it fits); network state/SSID; battery
     glyph+%; performance profile name (`Balanced`/`Performance`/`Power Save`); refresh rate
     `NNHz` only when `playos_display_get_info()` succeeds with positive refresh; signed-in
     user name when signed in; thermal warning chip only when state is `WARM`/`HOT`/
     `CRITICAL` (normal state stays quiet). **Not present:** wattage (never show `15W` or
     similar); temperatures are **not** in the default full HUD (they remain in
     Settings/System/Power/About where they already live — do not add new panels for them).
   - Compact: clock + battery glyph/% + network state only (no wordmark/user/profile/refresh/
     thermal). Off: hidden; screens reserve a small top margin (~0.02H) so layouts stay
     intentional.
   - **Drop order (full, when width is tight):** date → signed-in user → SSID text (keep
     network icon/state) → profile name → refresh → clock (keep wordmark + battery + network
     icon + thermal chip if elevated). Left side: `PlayOS` wordmark, clock, then date if it
     fits. Right side visual order: signed-in user, network icon/SSID, performance profile,
     refresh, battery glyph/%. Thermal chip replaces the right-end slot when elevated, or sits
     immediately left of battery when space allows (never hides battery). Use theme colours
     with contrast on all 5 themes; truncate/ellipsis long names.
8. **Final icon set + procedural fallback:** add original PlayOS icon assets under
   `playos-shell/assets/xmb/icons/` as monochrome white-alpha 256×256 PNGs with editable SVG
   sources, `LICENSE` + `README` (origin: original PlayOS artwork, no third-party marks), and
   a manifest/registry covering exactly these 16 names/files:
   `games`, `settings`, `network`, `system`, `power`, `profile`, `guest`, `add-user`,
   `sleep`, `restart`, `shutdown`, `search`, `sort`, `launch`, `favorite`, `screenshot`
   (`<name>.png` + `<name>.svg`). Icons are tinted by the active theme/accent at draw time.
   Load `/usr/share/playos-shell/assets/xmb/icons/<name>.png` then repo-relative
   `assets/xmb/icons/<name>.png`; missing load falls back to a procedural draw function for
   **every** registry entry (extend `media_bar_category_icon` style; never a blank box).
   Category icons may keep the existing Lucide PNGs as fallback art but must resolve through
   the new registry. Update CMake install patterns to include `*.svg`, `LICENSE`, `README`;
   verify packaged assets in rootfs and on device. Add headless registry/fallback test.
9. **Performance/quality gates:** 1920×1080 shell interactions at 60 fps target (frame p95
   <16.7 ms on the Ally for navigation/transitions), no memory growth, no new warnings
   (`-Wall -Wextra`, C99), all dimensions fractions + dpi_scale, no dynamic allocation in hot
   render paths; idle ~8 fps / low CPU unchanged; reduce-motion and all five themes honored;
   controller-only navigation preserved; touch preserved; one global state struct.
10. **Compatibility and tests:** existing settings persisted keys/flows, launch/return,
    update check, screenshots, user manage/OSK/power, recovery/installer flows unchanged.
    Extend host tests without requiring a display: update `test_theme` for the new typography
    metrics and add 3 new targets `test_icons`, `test_hud_model`, `test_layout_math`
    (ctest total becomes 10 suites: 7 existing + 3 new, with `theme` updated). Device
    verification via Ally screenshots/logs/bench. No changes to platform-api, compositor,
    init, runtime, samples, or graphics.
11. **Typography (modern sans):** vendor an OFL-1.1 modern sans (Inter Regular + SemiBold —
    or Medium if SemiBold is unavailable) under `playos-shell/assets/fonts/` as
    `Inter-Regular.ttf` / `Inter-SemiBold.ttf` with `LICENSE-Inter.txt`, committed to the
    repo (network may be used to fetch upstream at implementation time; record source/version
    in the license/README). `render_font_init()` load order: installed
    `/usr/share/playos-shell/assets/fonts/Inter-*.ttf`, repo-relative
    `assets/fonts/Inter-*.ttf`, legacy Silkscreen root paths, Raylib default. Keep the
    other TTFs as fallback. Revise `ui_metrics.c`: load atlas at 96 px; `render_font_size`
    maps `scale*7` to nearest of `{16,20,24,28,32,40,48,64,96}`;
    `render_font_spacing(size) = max(0.5f, size * 0.03f)`; update
    `render_draw_text_gradient` to use the same size/spacing helpers. Update `test_theme.c`
    expectations accordingly (document new expected values; `render_font_size(7.65)` etc. no
    longer assert Silkscreen results). Use role sizing via tokens (title 0.044H, header
    0.030H, focus item 0.026H, body 0.022H, meta 0.018H, HUD/hint 0.017–0.018H) as scale
    inputs (px/7) rather than adding per-screen magic numbers; verify truncation/ellipsis
    helper across long names/descriptions/SSIDs.

---

## Design

### Visual language and tokens (locked; implementation may refine values ≤10%)

- Palette derives from active `media_bar_theme` (five themes + accent). Default `blue`
  matches the reference mood: deep navy base (concept samples `#051030`/`#07193f`/`#0a2e56`/
  `#124972`), cyan focus/accent (`#286087`–`#5cc8ff` family), near-white primary text
  (`#f2f7ff`-like), cool dim text (`~0.62` alpha/value). `dark`, `midnight`, `high-contrast`,
  `oled` keep their existing `bg` and derive the same tokens; never hardcode a palette in a
  screen. Add a small token helper (e.g., `media_bar_theme_mix()`) so glass/wave/focus tints
  are computed from `bg/text/dim/accent/focus`, and `high-contrast`/`oled` reduce decoration
  (contrast: text ≥7:1 on high-contrast; OLED no glow/waves on pure black).
- Shared visual primitives (in `render_util` / `ui_chrome`): rounded rectangle (`DrawRectangleRounded`
  radius ≈ `0.018H`), rounded outline, flat glow/soft halo (2–3 concentric translucent circles
  or rounded rects — no fullscreen shader), glass panel = theme-derived fill (~8–14% white
  mix, alpha 0.55–0.75) + 1–2 px light border (alpha 0.18–0.30) + drop shadow offset
  `0.004H` (alpha ~0.20); focus state = accent border alpha ~0.85 + accent glow halo
  (alpha 0.22–0.35) + scale 1.04–1.06 (no scale under `reduce_motion`); chip/pill; clipped/
  ellipsis text (`render_draw_text_clipped` — truncate with `...` to a max width, measure
  with the active font). All x/y/w/h are fractions of output width/height × `dpi_scale`.
- Layout safe areas: top HUD strip `0.060H` (min 24 px; Off mode collapses to `0.020H`),
  bottom hint strip `0.065H`; content region `y ∈ [top+0.02H, H−0.065H−0.015H]`; side margin
  `0.030W`. Every screen, modal, OSK and toast respects these; toast sits below the HUD,
  screenshot thumbnail above the hint bar, modals center inside the content region.
- Typography (Decision 11): modern sans loaded as regular/semibold; role sizes as fractions
  of `H` converted to scale (`px / 7`): display/title `0.044H` (~48 px), screen header
  `0.030H` (~32 px), focused item/card title `0.026H` (~28 px), body `0.022H` (~24 px),
  meta/label `0.018H` (~20 px), HUD/hint `0.017H` (~18 px). Use bold/semibold only for
  headings/focus values; truncate/ellipsis every user/game/SSID/description string.
- Procedural background: themed vertical gradient (top lifted/accent-tinted, bottom deeper)
  + 2–3 flowing translucent ribbon bands (thick sinusoidal polylines built from 16–24
  segments each, lower-left/lower-right anchors as in concepts, alpha 0.06–0.18, widths
  `0.012–0.035H`) + 4–6 large soft bokeh/glow circles near corners (alpha ≤0.10). Deterministic
  from a `bg_anim_time` accumulator in the shell state; **only advance `bg_anim_time` while
  the shell is in a busy window** (`input activity`, `screen_change_until`, `media_bar_busy`,
  `screen_users_busy`, modal/toast/update busy) and never when `reduce_motion=1`; otherwise
  draw a static frame at the frozen time. No per-pixel loops, no fullscreen shader, bounded
  draw calls (~30–60 primitives). `high-contrast`/`oled` draw the gradient only (no ribbons/
  glow); `dark`/`midnight` use reduced ribbon alpha. Expose one shared painter
  (`media_bar_background_draw(s)` or renamed `shell_background_draw(s)`) used by all screens
  including Users; Recovery/Installer use a simple static gradient/basic shapes path only
  (no shaders, no ribbons) so the no-GL path stays safe.
- Animation/easing: reuse `MB_EASE_RATE 16.0f` style exponential easing; transition time
  0.18–0.25 s; focus scale/glow/offset animates via `anim_until`/`busy`; `reduce_motion`
  snaps all offsets/scales. Idle policy unchanged: ~8 fps idle (`PLAYOS_IDLE_FPS`), full rate
  only while busy; `media_bar_busy()`/`screen_users_busy()` must include the new transition
  animations so the background/easing gets full-rate frames only during interaction and then
  settles.

### Screen layouts (fractions; locked semantics, visual tuning allowed)

- **Home/Media Bar (`media_bar.c` + `screen_home.c`):**
  - Left vertical rail: `x 0.04–0.23W`, five existing categories stacked with centers
    `y_i = 0.20H + i·0.128H` (i=0..4). Active icon `0.095H`, inactive `0.062H` (eased size),
    label beneath at `0.018H` text; active has accent glow + accent bar (`0.004W × 0.075H`)
    at `x≈0.025W`; inactive alpha ~0.55. Rail order stays Games, Settings, Network, System,
    Power; use registry icons + labels.
  - Right content area: `x 0.26–0.96W`, focus center `y≈0.50H`. Items are horizontal cards:
    Games tiles `0.24W × 0.30H` (pitch `0.24W`), other categories cards `0.32W × 0.24H`
    (pitch `0.36W`), focus scale/glow eased; off-focus cards alpha ~0.55/scale ~0.92. Card
    contents use existing data only: game art/icon, display name, version/playtime/size
    when valid; category rows show existing item label/value/state. Games: flatten visible
    `library.rows` to game rows; group headers render as non-selectable section labels/
    dividers above their shelf run (no header focus; skipped by navigation), preserving
    Favorites/Recently Played/All Games, filter and search. Empty/no-games/no-results states
    show centered glass message. Search chip (`Search: "..."`) sits at `y≈0.16H` in content
    area. Touch: tap on rail category area selects category; tap/drag on horizontal content
    selects/activates item using new geometry.
  - Navigation: Up/Down (d-pad + stick Y) category wrap; Left/Right (d-pad + stick X)
    item (clamp as today); L1/R1 category prev/next; A activate; B back (existing); SELECT
    opens Game search on Games; repeat 0.30 s/0.09 s and stick threshold 0.60 kept; Settings
    opens `SCREEN_SETTINGS` as today. `media_bar_state` offsets map to rail (vertical) and
    content (horizontal) indices; keep one global state struct.
- **Game Detail (`screen_game_detail.c`):** full-screen themed background; content within
  safe area. Hero row: game art/icon card (`~0.24H` square) at left (`x≈0.09W`), large
  title (`0.044H` bold, ellipsis) and metadata line (`version · size · favourite state`) to
  its right; glass description panel (`x 0.06–0.94W`, below hero, scissored/scrollable as
  today); stats chips for Played / Last played when available; keep existing data only;
  bottom hint bar: `A Launch` (when running: existing return/terminate wording unchanged),
  `Y Favorite`, `B Back`. Launch/terminate/favourite logic unchanged.
- **Login/user picker (`screen_users.c`):**
  - Full-screen themed background/glows; PlayOS wordmark/header and top HUD; centered
    heading/prompt at `y≈0.15H`; horizontal card carousel centered `y≈0.50H`.
  - Fixed card order: `Create New User` (add-user icon, label), existing profiles in existing
    picker order, `Guest` last. Card `0.22W × 0.34H`, pitch `0.25W`; up to 4 cards visible
    at 1920×1080 with eased horizontal pan; avatar circle `0.16H` diameter filled with the
    profile colour + large initial; name below (`0.026H` bold, ellipsis); focus = accent
    ring/glow + slight scale; active profile gets a clear marker/badge (`Active profile`);
    secondary line only from real state (`Signed in` / `Guest session` / creation action).
    Create New User opens existing OSK name entry flow (user name validation unchanged);
    Guest sign-in wipes on exit per existing S21 semantics.
  - Manage (X on existing user), Recolour, Delete-with-data, rename OSK, Power confirm
    (Rest Mode/Restart/Turn Off) restyled as centered glass modals over dimmed backdrop
    (`dim alpha ~0.55`) inside safe area; internal row navigation/hints preserved.
  - Navigation: Left/Right card (wrap), L1/R1 existing page/jump behavior, A sign-in/create,
    X manage, START power, B back (switch mode only); touch preserved. Bottom colored-badge
    hints: A Sign in (or Create), X Manage (existing user), L1/R1 Browse, START Power, B Back
    (switch). No fictional fields/marks.
- **Other screens (Settings, About, Time, Gallery; Home categories Network/System/Power
  panels; Recovery/Installer):** shared HUD + header (`PlayOS` wordmark/context title) +
  hint bar + glass list/detail rows/cards + typography tokens; safe areas avoid overlap
  with HUD/hints/modals/toasts. Keep all existing tabs/rows/actions/labels/key bindings and
  modal flows functionally identical (Settings tabs Display/Audio/Power/Input/Appearance,
  Network list/OSK/actions, System update/install/screenshot/about/time/switch/logout, Power
  rows, Time sync/offset/manual, About info, Gallery grid). Recovery and Installer keep
  rail-less behavior and **must not use new shaders, ribbons or heavy effects** — static
  gradient + basic rectangles/text only; still follow safe-area/header/hint tokens and
  respect `status_bar_mode` using basic primitives.
- **Modals/toasts:** existing system/user/power/update modals, OSK text entry, toast and
  screenshot thumbnail render above the new surfaces and use glass tokens; ensure none is
  hidden behind top HUD or bottom hint bar.

### Status HUD and hint bar (module contracts)

- `hud_model.c/.h` (pure, no Raylib): input struct built from shell state (`mode`, cached
  `power_info`/valid, `net_state`/`net_ssid`, `shell_clock_text` outputs + valid flag,
  cached display refresh, signed-in user name, theme) → ordered slots for left (PlayOS
  wordmark, clock, date) and right (user, network, profile, refresh, battery, thermal chip)
  with priorities/drop order, compact/off subsets, and formatting rules. No fabricated
  values: battery `--` when invalid; profile `--` when invalid; refresh only when
  `playos_display_get_info()` succeeds and `refresh_rate > 0` (cache at startup and refresh
  periodically/on status refresh, clamp sane range); thermal chip only `WARM/HOT/CRITICAL`;
  user only when `profile_signed_in && name[0]`; network state/SSID from existing helpers.
  Compact = clock+battery+network only; Off = none. Drop order per Decision 7. Lengths
  truncated/ellipsized to fit.
- `shell_hud.c` (Raylib): top translucent strip (`0.060H`, theme/bg tint, hairline bottom
  border), draws slots from `hud_model`, battery glyph (reuse existing logic/colors +
  charging bolt), network icon/state, thermal warning chip colors, theme-contrast text.
  Replaces `main.c:shell_status_bar_draw` (keep a thin wrapper for call sites); drawn after
  screen content on all shell screens incl Users, Recovery, Installer. `status_bar_mode`
  setting remains `Off/Compact/Full` persisted unchanged.
- `ui_chrome.c` + hint bar helper: `ui_hint_bar_draw(s, hints, count)` draws translucent
  bottom strip + colored rounded badges (A green, B red, X blue, Y amber; L1/R1, START,
  SELECT, d-pad neutral) + label text, respects safe area/theme; each screen supplies its
  existing action labels; modals/OSK hide the underlying hint bar and draw their own inside
  the modal. Central helper prevents drift.

### Module layout (locked for headless testing)

- Add `src/ui_tokens.h` (fractions/roles/colors helpers), `src/layout_math.c/.h` (pure:
  rail/content geometry, category/item centers, point→category/item hit-testing, nav
  mapping), `src/hud_model.c/.h` (pure HUD model), `src/icon_registry.c/.h` (pure registry
  tables/ids/paths/fallback kind), `src/shell_icons.c/.h` (Raylib texture cache/loading/
  tint/procedural fallback; `media_bar_category_icon` delegates), `src/shell_hud.c` (HUD
  draw), `src/ui_chrome.c/.h` (glass/cards/chips/hint bar/header helpers).
- Extend `render_util.c/.h` with rounded rect/outline, glow helper, clipped/ellipsis
  text draw; update `render_font_init`/gradient helper/`ui_metrics.c` per Decision 11.
- Add state fields to `struct playos_shell`: `double bg_anim_time; bool display_info_valid;
  int display_refresh_hz;` (cache via `playos_display_get_info`); no new globals.
- `media_bar_background.c` becomes the shared background painter (keep exported
  `media_bar_background_draw(struct playos_shell *)` for compatibility); reads
  `bg_anim_time`, theme, and busy/reduce-motion policy from state/helpers.
- `CMakeLists.txt`: add new `.c` files to `SHELL_SOURCES`; install patterns add `*.svg`,
  `LICENSE`, `README`; add 3 new test executables/tests.

### Assets, icons, procedural fallback

- `playos-shell/assets/fonts/`: add `Inter-Regular.ttf`, `Inter-SemiBold.ttf` (or
  `Inter-Medium.ttf`), `LICENSE-Inter.txt` (OFL-1.1) and a short README noting upstream
  source/version; prefer these in `render_font_init` (installed then repo path), keep
  Silkscreen root TTFs as fallback. Remove unused font files only if no test/reference
  needs them; otherwise leave them.
- `playos-shell/assets/xmb/icons/`: `games.png/.svg`, `settings`, `network`, `system`,
  `power`, `profile`, `guest`, `add-user`, `sleep`, `restart`, `shutdown`, `search`, `sort`,
  `launch`, `favorite`, `screenshot` — 16 names, 256×256 white-alpha PNG + editable SVG,
  `LICENSE`, `README`. Registry in `icon_registry.c` maps enum/id/name/file/fallback kind;
  `shell_icons.c` loads installed `/usr/share/playos-shell/assets/xmb/icons/<name>.png` then
  repo-relative `assets/xmb/icons/<name>.png`, caches textures (non-hot-path), tints by
  draw colour (theme/accent), and calls procedural fallback draw for every id when texture
  invalid. Existing `media_bar_category_icon` becomes a wrapper/fallback; missing file never
  leaves blank space/box.
- Verify host repo path + target install path + `rootfs.squashfs` contains PNG/SVG/LICENSE/
  README and fonts; update `playos-shell/AGENTS.md` asset/visual notes at the end.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Add OFL Inter font + revamped typography metrics/tests; implement tokens/glass/background/HUD/hint-bar/chrome helpers + pure `hud_model`/`layout_math`/`icon_registry` modules; restyle Media Bar/Home vertical rail + navigation/touch; restyle Game Detail, Login/user picker + modals; restyle remaining shell surfaces; add final XMB icon assets (SVG+PNG+license+README) + `shell_icons` registry/procedural fallback; update CMake sources/install/tests; update shell AGENTS/README notes if behavior/asset paths change |
| `playos-refdistro` | Rebuild `playos-shell`/images and verify packaged assets + rootfs/device screenshot evidence; no product/renderer/package-dependency changes |
| `playos-spec` | This sprint (reviewed implementation-ready); update any architecture/shell notes only if behavior/asset paths change; Result/roadmap at close-out |
| `playos-memorymap` | Close-out: STATUS row, shell/graphics module docs/recipes, any new gotchas (keep `08-gotchas.md` under 14k tokens); run `check-map.sh` |

No changes to `playos-platform-api`, `playos-compositor`, `playos-init`, `playos-runtime`,
`playos-samples`, `playos-tools`, or graphics stacks.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S60-T1 | Typography + shared visual foundation: add Inter OFL font + load order, revise `ui_metrics.c`/gradient helper + `test_theme`; add `ui_tokens.h`, `render_util` rounded/glow/ellipsis helpers, `ui_chrome` glass/hint/header helpers, shared background waves (`bg_anim_time`, static idle/reduce-motion, theme gating), top `hud_model`+`shell_hud` (full/compact/off, real fields only, cached display refresh, thermal warning, drop order), `layout_math` module, safe-area tokens; preserve idle policy | `playos-shell` | done |
| S60-T2 | Restyle Home/Media Bar to left vertical icon rail (5 categories) + right horizontal cards/Games shelves with eased focus; flatten Games rows in existing group order with non-selectable headers; new Up/Down category + Left/Right item nav (stick Y category/X item), L1/R1, touch hit-testing via `layout_math`, Search chip, empty states, hint bar; restyle Game Detail hero with existing metadata/actions | `playos-shell` | done |
| S60-T3 | Restyle Login/user picker as horizontal profile-card carousel (Create New User → existing users → Guest), avatar/colour/active marker, real subtitles only, eased pan/focus; restyle Manage/Recolour/Delete/OSK/Add User/Power modals as glass modals; preserve S21 behavior/data/hints; no fictional metadata | `playos-shell` | done |
| S60-T4 | Restyle Settings, About, Time, Gallery and Home Network/System/Power panels to shared visual system (HUD/header/glass cards/hint bar/safe areas) without functional regressions; restyle Recovery/Installer with basic-primitive static path (no shaders/ribbons) and verify no-GL safety | `playos-shell` | done |
| S60-T5 | Add final original icon set under `assets/xmb/icons/` (16 SVG+256px PNG+LICENSE+README), `icon_registry` pure module + `shell_icons` loader/tint/cache/procedural fallback for every icon; update CMake sources/install patterns; add headless `test_icons`, `test_hud_model`, `test_layout_math`; verify theme/accent derivation | `playos-shell` | done |
| S60-T6 | Verification: host build + all ctests, packaged asset/rootfs check, rebuild/deploy shell to Ally, capture 1080p screenshots for all surfaces/themes/reduce-motion/status modes, test user/power/OSK/manage/game launch/update/recovery flows, measure interaction frame time (~60 fps) + idle ~8fps/no busyloop; fix regressions and record evidence | `playos-shell`, `playos-refdistro` | done (core evidence; parked checks in Result) |
| S60-T7 | Close-out: Result with screenshot/perf/flow evidence and parked human checks, pins (`PLAYOS_SHELL_COMMIT`/`PLAYOS_SPEC_COMMIT`), roadmap/STATUS/memory-map notes, `check-sprints.sh` + `mdbook build` + `check-map.sh` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. **Visual system + typography:** Home/Media Bar, Game Detail, Login/user picker, Settings,
   Time, About, Gallery and the Home Network/System/Power category panels, Recovery and
   Installer share the XMB-inspired PlayOS visual language (themed navy wave/glow background,
   frosted glass, cyan focus accents, top status HUD, bottom controller-badge hint bar,
   modern sans typography) using **PlayOS** branding only; no `OpenXMB`, Steam/EmuDeck/Xbox/
   Game Pass or Sony-derived names/icons; all five themes (`blue/dark/high-contrast/oled/
   midnight`) and accent choices remain readable and styled; Inter font committed with
   OFL license and loaded from installed/repo paths with Silkscreen/raylib fallback.
2. **Home/Media Bar:** left vertical rail shows the five existing categories with final
   icons/labels; right content area shows existing horizontal cards/shelves (Games groups/
   search/favorites included with non-selectable group headers); Up/Down changes category,
   Left/Right moves item (stick Y category / X item), L1/R1 category, A/B/SELECT/touch
   semantics preserved with smooth easing; Settings screen Up/Down row nav unchanged;
   reduce-motion disables motion; `layout_math` host-tested.
3. **Login/user picker:** horizontal profile-card carousel in fixed order Create New User →
   existing users → Guest with avatar/colour/active marker and only real subtitles; A sign-in/
   create, X Manage, L1/R1 browse, START Power (Rest/Restart/Turn Off confirm), B back (switch
   mode), Add User OSK + colour + delete-with-data manage flow all work; no auto-login/
   linked-service/last-active fictional fields; modals restyled without behavior loss.
4. **Game Detail + other screens:** Game Detail hero/info/action layout uses existing
   title/version/description/playtime/last-played/size/favourite data and works (A launch,
   Y favourite, B back/terminate); Settings/About/Time/Gallery/Network/System/Power category
   panels remain functionally unchanged with consistent headers/safe areas/glass/hints and
   no overlap; Recovery/Installer remain no-GL-safe (basic primitives, static background)
   with safe areas and HUD/hint compliance.
5. **Status HUD:** top strip honors `status_bar_mode` Off/Compact/Full and Decision 7 drop
   order; full shows PlayOS wordmark, clock/date, network state/SSID, battery %, performance
   profile name, refresh rate only when `playos_display_get_info()` returns positive refresh,
   signed-in user, thermal warning only when elevated; compact shows clock/battery/network;
   no fabricated wattage; temperatures remain in existing Settings/System/Power/About UI;
   `hud_model` host-tested for field selection/formatting/drop order.
6. **Icons:** final original icon set (exact 16-name registry: games/settings/network/system/
   power/profile/guest/add-user/sleep/restart/shutdown/search/sort/launch/favorite/screenshot)
   committed as SVG+256px PNG with LICENSE+README, installed in target rootfs and loaded on
   device and from repo assets; procedural fallback renders every icon if a file is missing;
   headless `test_icons` covers registry completeness/fallback/tint derivation.
7. **Performance/quality:** 1920×1080 interaction transitions reach 60 fps target with frame
   p95 <16.7 ms measured on Ally; idle stays ~8 fps/low CPU with no continuous full-rate
   animation/wave advancing (`bg_anim_time` frozen idle); reduce-motion static; no new
   compiler warnings; C99/no hot-loop allocation/no hardcoded pixels; shell host tests total
   10 suites (7 existing + 3 new, `theme` updated) all pass.
8. **Regression/evidence:** all existing shell flows verified on the Ally (launch/return,
   user switch/add/guest/manage/power, update check, screenshot, settings/theme persistence,
   network screen, recovery/installer smoke) with an evidence set: 1920×1080 screenshots of
   Home (each category incl. Games groups/search/empty + Game Detail), Login picker + Manage/
   Colour/Delete/Power modals, Settings tabs, About/Time/Gallery, Recovery/Installer; themes
   blue/dark/high-contrast/oled/midnight; reduce-motion on/off; status Off/Compact/Full; one
   smaller host window (e.g. 1280×720) for scaling; fallback run with asset files renamed;
   `playos-dev bench`/logs for p95 + idle fps/CPU; package/rootfs contains updated assets/
   fonts/icons; no changes outside allowed repos; `check-sprints.sh`, `mdbook build`,
   `check-map.sh` clean; Result filled and pins/roadmap/STATUS updated.

---

## Test Strategy

- **Host (Layer 1):** `playos-shell` configure/build with `-DBUILD_TESTS=ON`; expect 10
  ctest suites: existing `library_view`, `theme` (updated for Inter metrics:
  `render_font_size` set `{16,20,24,28,32,40,48,64,96}`, spacing `max(0.5, size*0.03)`),
  `timezone`, `settings`, `gallery`, `update_flow`, `shader_compat`, plus new
  `icons` (16-name registry completeness, name/file/fallback mapping, theme/accent tint
  derivation), `hud_model` (Off/Compact/Full fields, drop order, refresh suppressed when
  invalid/≤0, thermal chip only elevated, no watts, truncation), `layout_math` (rail/content
  geometry, category/item centers, hit-testing, nav mapping, Games header skipping). Run with
  repo-relative fonts/icons and with assets hidden/renamed to prove fallback; static check
  for forbidden branding strings and zero new compiler warnings.
- **Host/QEMU visual smoke (Layer 4):** build shell; launch under host Wayland/emulator if
  available (`PLAYOS_DEBUG_SCREEN=...` for screens) at 1920×1080 and one smaller window
  (e.g. 1280×720) and capture representative screenshots; QEMU boot/shell smoke if
  available (TCG is slow; record result).
- **Device (ROG Ally, Layers 5–6):** rebuild `playos-shell` package (assets included) and
  deploy via `playos-dev` hot-swap or rebuilt dev image; capture the Acceptance 8 evidence
  set (all screens/panels, 5 themes, accents, reduce-motion, status Off/Compact/Full,
  fallback); verify controller navigation (devd virtual gamepad + owner), touch hit regions,
  all S21 user/power/OSK/manage flows and existing game launch/return, update check,
  screenshot, settings persistence, recovery/installer smoke; measure `playos-dev bench`/
  compositor fps + idle CPU (~8 fps idle baseline) and interaction frame p95; confirm
  `bg_anim_time`/waves do not advance at idle; inspect `/data/log/shell-stderr.log` for
  errors/warnings.
- **Packaging:** rebuild shell/assets and verify `output/ally/target/usr/share/playos-shell/
  assets/fonts/` (Inter + license), `assets/xmb/icons/` (16 PNG+SVG+LICENSE+README) and
  `rootfs.squashfs` contain them; production debug sweep unchanged.
- **Docs/spec:** `tools/check-sprints.sh`, `mdbook build`, `playos-memorymap/tools/check-map.sh`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Animated waves keep shell at full-rate idle, regressing battery/idle policy | Advance `bg_anim_time` only in busy/input/transition windows; static frame at idle and reduce-motion; verify idle ~8 fps/CPU via bench/logs; keep `media_bar_busy` semantics |
| New sans font changes metrics and breaks layout/tests or text overflows | Update `ui_metrics.c`, gradient helper and `test_theme.c` together; use role tokens + ellipsis helper; verify all screens at 1080p and 720p; keep Silkscreen fallback if Inter assets are missing; include OFL license |
| Themed backgrounds break high-contrast/OLED or make text unreadable | Derive from theme tokens; subdue/disable decoration for high-contrast/OLED; check contrast and screenshots across all 5 themes/accents; add theme test |
| Layout/input remap breaks navigation, touch, or existing actions | Centralize layout/navigation helpers; preserve A/B/SELECT/L1R1/START/touch semantics; host tests for layout math; device walkthrough of all flows |
| Scope creep from concept images (auto-login, launchers, albums, fake metadata) | Decisions 1–2 lock existing features/data only; review diffs against no-new-feature rule; omit absent fields |
| Status HUD moves/overlaps content or loses data | Reserve top safe area across all screens/modals; preserve Off/Compact/Full settings; real fields only; keep temperature info accessible; screenshot all screens |
| Icon assets/licensing/install failure or blank icons | Original SVG+PNG with license/README; registry completeness + fallback test; update CMake patterns and verify target/rootfs/device paths; keep procedural fallback for every icon |
| Performance/large glass/wave overdraw on Ally | Bound draw calls (few ribbons/glows), no fullscreen shader overdraw, measure p95 frame time and idle CPU on device; simplify for OLED/high-contrast if needed |
| Stale package/assets on device | Rebuild shell package (`playos-shell-rebuild`/dirclean), verify asset files in squashfs/target, hot-swap with `playos-dev`, compare hashes; G-006/G-030 |
| Human-only aesthetic judgement | Capture before/after screenshots and owner review; park subjective tone/motion checks explicitly in Result/STATUS |

---

## Result

**Closed:** 2026-12-18 — implementation complete; core Ally surfaces verified; verification
gaps parked below.

- **Shell commits:** `0e4834f` (S60 visual system, HUD, login cards, icons) + `06040ff`
  (shell AGENTS notes + verification cleanup). `playos-spec` reviewed in `4db7b81`.
- **Host:** clean `cmake -B build -DBUILD_TESTS=ON` build and **10/10 ctests** passed
  (`library_view theme timezone settings gallery update_flow shader_compat layout_math
  hud_model icons`); no new warnings in touched files. Inter Regular/SemiBold + OFL license
  committed; 16 original SVG+256px PNG icons + LICENSE/README committed; `test_icons`
  verifies registry/64px SVG/256px PNG/fallback/theme derivation headlessly.
- **Buildroot target:** `playos-shell-dirclean` + `playos-shell` rebuilt →
  `output/ally/target/usr/bin/playos-shell` sha256 `7d68a5e…` (deployed via `playos-dev
  deploy` with assets); target contains `assets/fonts/Inter-*` and all 16
  `assets/xmb/icons/*.png|svg` + LICENSE/README.
- **Ally (1920×1080, virtual pad via devd, screenshots + OCR):**
  - Login/user picker: card order Create New User → Player 1 → existing users → Guest;
    active-profile marker, colour avatars, real subtitles only; coloured hint bar.
  - Manage modal: opened via X (virtual-pad WEST/NORTH remap verified); crop OCR confirms
    "USER OPTIONS / nikmes / Change colour / Delete" and hints; Rename OSK opens.
  - Home/Media Bar: vertical category rail, horizontal game cards, "Recently Played" group
    header non-selectable, focused card glow/scale, search/empty paths wired, hint bar.
  - Top HUD (`status_bar=full`): PlayOS wordmark, clock+date, network SSID, signed-in user
    chip, Balanced profile, battery glyph/%; thermal quiet; no wattage. Refresh hidden
    because the display API returned no positive refresh on this unit (expected fallback).
  - Game Detail hero (title/chips/description/stats/hints); Settings Display, Appearance,
    Audio and Power tabs; About; Gallery grid; Recovery Mode; Installer (no-disk) and
    installer-confirm; Network and System panels.
  - Idle policy: shell logs 8.2–8.4 fps, frame p50 8.0 ms / p95 8.1 ms; background
    `bg_anim_time` frozen at idle. Device original state restored (`theme=midnight`,
    `status_bar=off`, active `default`).
- **Parked checks (code done; proof missing — not claimed as verified):**
  1. Screenshot matrix for all 5 themes/accent modes (blue/midnight/full+off observed),
     high-contrast/OLED readability, reduce-motion on/off visual pass.
  2. Procedural icon fallback run with asset files renamed (host unit logic covered; not
     exercised visually on device) and 1280×720 host-window scaling pass.
  3. `playos-dev bench` interaction frame p95 <16.7 ms (only idle logs + screenshot-window
     fps observed; screenshot capture itself causes a capture spike).
  4. Physical controller/touch walkthrough; Game Detail launch/terminate; Settings/
     Network/System/Power action flows; Recovery/Installer no-GL hardware path.
  5. Full image rebuild for persistence (dev/prod squashfs + QEMU boot smoke); only the
     `playos-shell` package was rebuilt/deployed this session.

**Second verification pass (2026-12-18, after image rebuild):**
- **Themes/accent matrix:** 1920×1080 screenshots captured for `blue`, `dark`,
  `high-contrast`, `oled`, `midnight` (HUD full + Home) and accent `blue/teal/amber/violet`;
  all render distinct frames (distinct SHA-256; accent diff bbox covers icons/cards), OCR
  finds PlayOS HUD + Games/Recently Played. `reduce_motion=true` accepted, persisted and
  rendered after restart (screenshot captured); device settings restored to
  `theme=midnight`, `status_bar=off`, `reduce_motion=false`, active `default`.
- **Procedural icon fallback on device:** hid `assets/xmb/icons` and
  `assets/media_bar/icons` under the hot-swap asset staging root, restarted shell, captured
  Home — procedural glyphs rendered (no blank boxes/crash); both directories restored.
- **720p host pass:** `weston --backend=headless --width=1280 --height=720` + host shell
  (`PLAYOS_DEBUG_SCREEN=home`): window ready `1280x720`, Inter loaded from repo assets,
  ran 5 s and exited cleanly via SIGTERM (no gamepad/audio/manager in host env expected).
- **Flow checks:** Game Detail opened via A, launched `com.playos.sample-cel-shading` via
  IPC (`running: true`, `async: game started`), terminated via devd (`terminated: true`,
  `running: false`, shell returned to detail); Settings opened via rail + A and closed with
  B; Network panel rendered; System rail → About opened/closed; Power rail rendered; Manage
  modal + Rename OSK verified earlier.
- **Interaction perf (continuous virtual-pad navigation):** 51.3–55.5 fps,
  frame p50 16.7 ms, **p95 19.3–19.4 ms** (vsync/period jitter; strict <16.7 ms target not
  met); idle unchanged at 8.2 fps / p50 8.0 ms.
- **Fixes from verification:** `4020cb3` — entering/switching to Games now selects the first
  game row instead of the non-selectable group header; `36201dc` — reduced ribbon segments
  (24→16) and glow layers (3→2) to trim full-rate overdraw.
- **Image rebuilds:** `make ally-build` and `make ally-production-build` both succeeded.
  `output/ally/images/rootfs.squashfs` (64 MB) and
  `output/ally-production/images/rootfs.squashfs` (59 MB) contain S60 shell + Inter
  fonts + all 16 `assets/xmb/icons/*.png|svg` + LICENSE/README (stripped target shell
  498,568 bytes). QEMU boot smoke not run in this pass.
- **Still parked:** physical controller/touch feel; human aesthetic/contrast sign-off
  (high-contrast/OLED included); Recovery/Installer no-GL hardware case (F3 no-DRM);
  QEMU boot smoke after image rebuild; strict p95 <16.7 ms (measured 19.4 ms).

**Follow-up (2026-12-18): login picker concept alignment.** The login/user picker was
updated beyond the original S60 decision 5: vertical left-aligned profile stack, no centred
title/subtitle block, `Last active` rendered from the new persisted `profiles.json`
`last_active_at` field (see `runtime-ipc.md` §Local user profiles; updated on
`SetActiveProfile`), and bottom-right monochrome circular button hints; the themed procedural
background is unchanged. Verified on the ROG Ally (`dev-login-20261218`) with a live sign-in
updating `last_active_at` and a restart showing `Last active: Today`.

**Follow-up (2026-12-18, concept alignment pass 2):** the picker now uses borderless rows on
the themed background, white corner brackets and a large glowing monochrome gamepad avatar on
the focused row, uniform circular monochrome glyphs (plus / gamepad / person) on the other
rows, and a compact top-right status capsule (time, network, battery, power profile, refresh,
`PLAYOS` label) plus a bottom-right capsule hint bar on the login screen. The login capsule
uses real HUD data and renders even when the global status bar is Off; other screens keep the
global status-bar setting. Verified on the ROG Ally at 1920×1080 (`status_bar=off` restored).
The PlayOS raylib EGL backend requests 4× MSAA with a single-sample fallback, rounded
rectangles use 16 corner segments, and the selection brackets draw without translucent
corner overlap for clean anti-aliased edges.

**Follow-up (2026-12-18, OpenXMB HTML implementation):** the login screen now follows the
supplied HTML prototype: deep-navy gradient with eight cyan wave ribbons and the handheld
outline on the right; top-right telemetry pill (12-hour clock, Wi-Fi, battery %/icon,
power profile, real display refresh from EDID preferred timing — `120Hz` on the Ally) with
Space Mono; profile stack using Space Grotesk/Ubuntu where the focused row is a
`glass-pill/35` 448×136 design-unit chip with four corner reticle ticks, a 104-unit glowing
cyan-shadow avatar and the last-active line, while unselected rows use 80-unit avatars at
60% opacity; footer hints (`A Sign-In`, `X Power`, `Y Profile Options`) are grouped on the
bottom-right in Space Mono/Ubuntu. Typography and avatar/icon sizes are enlarged from the
prototype defaults for handheld legibility. Design units are the 1280×720 reference scaled
by `H/720`; bindings map A sign-in, Y profile options, X/START power. Shell frame pacing
remains 60 FPS. Verified on the ROG Ally at 1920×1080 with MSAA active and fonts loaded
from the shell asset bundle.

**Follow-up (2026-12-18, Stitch OpenXMB Login (PS5) implementation):** the login screen
follows the Stitch `OpenXMB Login (PS5)` screen: top-left PlayOS brand pill and top-right
telemetry capsule; centered `Welcome Back to PlayOS` / `Who's using this handheld?` heading;
horizontal PS5-style profile card row (Add User, local profiles, Guest) with 192×256 design
unit cards, a 240×288 focused card scaled 1.05 with cyan glow, `#E6F2FF` border and 104-unit
avatar, and 80-unit unfocused avatars with initials/plus/person glyphs; 10 cyan wave ribbons,
horizon glow and the PS5 footer (`X Power` left, `A Sign In`, `Y Options`, `L1/R1 Switch
User` center, `AUTOMATIC LOGIN OFF` right). Typography/avatar/icon sizes are boosted from the
prototype defaults for handheld legibility; Space Grotesk/Ubuntu/Space Mono fonts are loaded
from the shell asset bundle. Bindings map A sign-in, Y profile options, X/START power,
L1/R1 previous/next user; shell frame pacing remains 60 FPS. The selected card is always
centred on screen; cards further from the centre are scaled down progressively and fade out
toward the left/right screen edges like a horizontal carousel. D-pad ABS_HAT presses now
record press edges so fast taps are not lost when press+release lands in one poll. Verified
on the ROG Ally at 1920×1080 with MSAA active, real 120 Hz EDID refresh, and virtual-pad
checks for D-pad navigation, Y Options modal, B back, and A sign-in.

**Follow-up (2026-12-18, Stitch OpenXMB Home (PS5) implementation):** `SCREEN_HOME` now
renders the Stitch `OpenXMB Home (PS5)` scene: top bar with PlayOS brand, Games/Media/Network
section pills, active-profile pill, telemetry capsule and settings button; horizontal real
game-tile carousel with focused 192-unit tile scaled 1.05, cyan glow and cover artwork from
installed game icons; selected-game hero with real version/playtime/last-played metadata and
three quick cards (`Launch`, `Favorite`, real `Performance` profile + refresh); 12 wave
ribbons, 28 particles and horizon glow; footer with `X Search`, `A Select`, `B Back`,
`Y Options`, `L1/R1 Switch Game` and `PlayOS / ROG Ally`. D-pad Left/Right switches tiles,
Down/Left/Right selects quick cards, Up reaches the top nav; A opens Game Detail on tiles or
activates the selected quick card, Y opens Settings, X starts library search, B returns to
the user picker or clears search. The classic Media Bar stays reachable through the Network
pill (legacy mode) for Network/System/Power. Verified on the ROG Ally at 1920×1080 with
virtual-pad tile navigation, quick-card focus and a live IPC launch/terminate of
`com.playos.sample-background-scrolling`.

**Follow-up (2026-12-19, PS5 Home recent row + Game Library):** the Home carousel now shows a
Store → up-to-ten recent games → Game Library tile row (no section label above it, tiles
anchored near the top nav and left-aligned with Store at the left edge; the row is sized so six
tiles fit horizontally at 1920×1080).
Nothing is rendered below the tile row yet — the hero meta/title and the three quick-action
cards are removed; a future pass will define what appears as the user cycles tiles. The
backdrop glow is anchored to the currently selected tile center instead of the screen center. Row
navigation clamps at Store and Game Library (no wrap); the selected slot stays at the
leftmost tile position and from the first recent game onward the row scrolls leftwards
underneath it. The focused tile grows 25% anchored at its top-left corner (extending right
and down) with the existing eased focus animation, and its title is drawn left-aligned from the
tile side (next tile column) in the gap beneath the unselected tiles at 27u, fading in quickly once the tile is nearly settled (0.045 s fade, relaxed
settle thresholds). Recent
games are the ten most recently played (falling back to library order when fewer exist);
the Store tile shows a placeholder toast and the Library tile opens the new Game Library
view. Game Library (PS5) shows `All Games (12)` / `Installed (7)` / `Demos (10)` filter pills
(L1/R1 cycles filters), a real `/data` free-space chip, the 4×3 cover-card grid with focus
glow, installed dots and download placeholders, and `A Play/Install Game`, `B Back`,
`Y Sort`, `L1/R1 Filter Tab` hints. Game entries/sizes/install flags/demo flags are
placeholders from the Stitch design; covers live under `assets/xmb/library/` (8 Stitch covers
plus 4 generated placeholders). Verified on the ROG Ally at 1920×1080 with Home row
navigation, Library open/filter cycling, and restored physical-controller session.

**Follow-up (2026-12-19, smooth 60 Hz pacing + event-driven idle/background):**
shell frame pacing is now vsync-aligned and absolute: `rcore_playos.c` requests a
`wl_surface_frame` callback before each swap, waits for it (bounded by the 16.67 ms
deadline so a hidden/stalled surface cannot deadlock), then sleeps to the absolute
deadline (`clock_nanosleep(TIMER_ABSTIME)`), landing on every second vblank of the
120 Hz Ally panel; `SetTargetFPS(0)` disables raylib's relative WaitTime sleep.
The pacing path is opt-in (`platform_playos_set_frame_pacing`) so the overlay and
installer keep the unpaced swap. The main loop is event-driven outside active
rendering: idle and suspended-behind-a-game states block in `poll()` on gamepad,
reserved-key, inotify, lifecycle and shell-listener fds instead of polling every
4 ms (idle redraw tick reduced from ~8 fps to 1 fps; the in-game suspended loop no
longer spins a full core). Analog-stick deflection past 50% counts as activity for
smooth stick scrolling while resting-drift events inside the deadzone are ignored.
Verified on the ROG Ally at 1920×1080: idle 1.0 fps at 0.0% shell CPU; continuous
virtual-pad carousel navigation 60.0 fps average (16.67 ms avg, p50 16 ms, p95
20 ms); shell 0.0% CPU while a sample game is foreground; shell resumed and idle
1.0 fps after game exit.
