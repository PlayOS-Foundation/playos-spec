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

**Status:** 🟡 Specified (2026-12-18) — implementation not started.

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
  and `dpi_scale`.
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
   column with a left **vertical icon/label rail** and a right content area (horizontal items/
   cards or tile shelves) using the existing 5 categories and existing Games groups/search/
   favorites. Navigation: D-pad/left-stick **Up/Down** moves category, **Left/Right** moves
   item; L1/R1 previous/next category; A select; B back; SELECT Game search unchanged; touch
   hit-testing recalculated; repeat/stick thresholds and reduce-motion preserved.
4. **Animated background policy:** implement a procedural, theme-driven XMB-inspired wave/
   glow backdrop (no external texture dependency) that animates only during busy/input/
   transition windows and settles to a static frame when idle; `reduce_motion=1` forces a
   static frame; `high-contrast`/`oled` themes keep restrained/disabled decoration and
   readable contrast. Must preserve idle ~8 fps and no continuous full-rate redraw.
5. **Login/user picker redesign:** restyle `screen_users.c` as XMB-inspired profile cards
   (Create New User, existing users in horizontal cards with avatar initial/colour ring and
   active-profile marker, Guest) with PlayOS header/top HUD/bottom hints; restyle Manage/
   Recolour/Delete/OSK/Add User/Power confirm modals consistently. Keep S21 behavior/data
   exactly: no auto-login, linked services, or last-active fields; only show real fields
   (`name`, `color`, active id, `profile_signed_in`, Guest semantics, created profile as
   existing). Existing quick flows A sign-in, X Manage, L1/R1 Browse, START Power, B Back
   (switch mode) remain.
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
     `CRITICAL` (normal state stays quiet). Do not show fabricated wattage; do not drop the
     existing temperature data from the accessible UI (keep in Settings/System/Power/About
     or as optional secondary full-mode text if it fits).
   - Compact: clock + battery + network state only. Off: hidden (safe area may collapse but
     screens must still look intentional). Use theme/text colours with contrast on all 5
     themes; implement drop-order/layout by fractions and truncation.
8. **Final icon set + procedural fallback:** add original PlayOS icon assets under
   `playos-shell/assets/xmb/icons/` as monochrome white-alpha 256×256 PNGs with editable SVG
   sources, license/attribution file, and a manifest/registry covering at least the five
   category icons plus user/action glyphs needed by the concepts and current flows:
   `games`, `settings`, `network`, `system`, `power`, `profile`, `guest`, `add-user`,
   `sleep`, `restart`, `shutdown`, `search`, `sort`, `launch`, `favorite`, `screenshot`.
   Icons are tinted by the active theme/accent at draw time. Every icon also has a procedural
   fallback (existing `media_bar_category_icon` approach extended to the registry) used if
   the file is missing; include a host test for registry/fallback and verify packaged assets
   in rootfs and on device. Update CMake install patterns if SVG/license files install.
9. **Performance/quality gates:** 1920×1080 shell interactions at 60 fps target (frame p95
   <16.7 ms on the Ally for navigation/transitions), no memory growth, no new warnings
   (`-Wall -Wextra`, C99), all dimensions fractions + dpi_scale, no dynamic allocation in hot
   render paths; idle ~8 fps / low CPU unchanged; reduce-motion and all five themes honored;
   controller-only navigation preserved; touch preserved; one global state struct.
10. **Compatibility and tests:** existing settings persisted keys/flows, launch/return,
    update check, screenshots, user manage/OSK/power, recovery/installer flows unchanged.
    Extend host tests (theme/icon registry/status-HUD formatting/navigation layout math or
    other pure helpers) without requiring a display; device verification via Ally screenshots/
    logs/bench. No changes to platform-api, compositor, init, runtime, samples, or graphics.

---

## Design

### Visual language and tokens

- Palette derives from active `media_bar_theme` (five themes + accent):
  deep navy/ink base, 2–3 layer wave bands tinted from accent/background, soft radial bokeh
  glow, frosted panels (background gradient + low-alpha light border + subtle shadow),
  primary text ~0.95, dim text ~0.55–0.65, focus/accent colour from theme; `high-contrast`
  and `oled` reduce/disable decorative gradients; never rely on colour alone for focus
  (scale/bar/marker + contrast).
- Shared `render_util` helpers for glass panel, rounded card/ring, gradient/glow, clipped
  text/ellipsis, chip/pill, controller badge hint row. All coordinates fractions of
  output width/height + `dpi_scale`; top safe strip (`~6%` or existing bar height) and bottom
  hint strip (`~6–7%`) reserved; content shapes fit remaining region across 16:9.
- Procedural background: 2–4 flowing ribbon polylines/bands with sinusoidal paths + gradient
  fade + soft glow circles anchored bottom-left/right per concepts; deterministic from
  `elapsed_time`/screen phase; static frame when idle/reduce-motion/oled/high-contrast; cost
  bounded (no per-pixel CPU loops; use a handful of thick polylines/circles/triangles, no
  fullscreen shader overdraw if avoidable). Screens call `media_bar_background_draw()` or a
  shared background helper; user picker/recovery/installer get matching static/animated
  surfaces (recovery/installer must keep no-GL-failure compatibility).

### Screen layouts (fractions; refine visually but keep these semantics)

- **Home/Media Bar (`media_bar.c`):** left vertical rail ~0.20–0.24 W with five category
  icons + labels stacked, active item larger/glowing with accent bar; right content region
  with horizontal item rows/shelves (or cards) at ~0.30–0.75 H; existing groups
  Favorites/Recently Played/All Games rendered as XMB shelves/tiles using existing library
  data; focused item glows/eases; header/top HUD in the reserved top strip; bottom hint bar
  with coloured A/B/etc badges. Empty/no-games/search/filter states restyled consistently.
  Up/Down category, Left/Right item; L1/R1 category; touch hit areas use new geometry.
- **Game Detail (`screen_game_detail.c`):** hero backdrop/tinted art/icon + large title, metadata
  (version/description/playtime/last-played/size), favourite state, actions (A launch,
  Y favourite, B back) with glass panels and hint bar; keep current launch/terminate logic.
- **Login/user picker (`screen_users.c`):** centered PlayOS header, prompt, horizontal
  profile-card carousel (Create New User, local users, Guest), active/highlight ring and
  colour accent, large initial/avatar placeholder, active-profile marker; existing OSK name
  entry, colour modal, manage list/rename/delete-data choice, power confirm modal (Rest Mode/
  Restart/Turn Off) restyled as glass modals; hints A Sign in / X Manage / L1/R1 Browse /
  START Power / B Back (switch). No fictional fields.
- **Other screens:** shared header/brand/top HUD, glass list/detail cards, bottom hint bar,
  consistent radii/typography; keep existing tabs/rows/actions/layouts functionally intact
  (Settings tabs, Network list/OSK, System update/install/screenshot/about/time/switch/logout,
  Power, Time, Gallery, About, Recovery, Installer). Modal overlays/toasts/screenshot
  thumbnails keep working above the new surfaces.

### Assets, icons, procedural fallback

- `assets/xmb/icons/` (new): `*.svg` sources + 256×256 `*.png` monochrome white-alpha
  exports for the list in Decision 8; `LICENSE`/attribution/README describing origin (original
  PlayOS work; no third-party marks). `media_bar_theme.c` or a new `shell_icons` module loads
  by registry name from installed path then repo-relative path, tints via draw colour, caches
  textures; missing load falls back to procedural draw functions (extend
  `media_bar_category_icon` style) so no blank icons. Add `test_icons`/extend `test_theme`
  covering registry completeness, fallback selection, and theme/accent colour derivation
  (headless).
- Update `CMakeLists.txt` asset install patterns to include `*.svg` / license/README patterns
  as needed; verify `output/ally/target/usr/share/playos-shell/assets/xmb/icons` and
  `rootfs.squashfs` after rebuild; verify host run from repo path and device run from
  `/usr/share/playos-shell/assets/`.

### Status HUD and hint bar

- Top HUD drawn by shared helper (`shell_status_bar_draw` moved/restyled) on all shell screens
  with reserved safe area; respects `status_bar_mode` and theme; compact/full/off; clock uses
  existing `shell_clock_text` (timezone-aware); network uses existing `net_state`/`net_ssid`
  (icon/state; SSID where fits); battery uses existing glyph/pct/charging; profile name via
  `shell_perf_profile_name`; refresh via new cached `PlayOSDisplayInfo` call (refresh only
  when valid); signed-in user name; thermal warning chip only non-normal. Drop/truncate
  gracefully with width fractions; no overflow.
- Bottom hint bar shared helper for consistent badges (`A`, `B`, `X`, `Y`, `L1/R1`, `START`,
  `SELECT`, d-pad) and labels per screen; keep in one place to avoid drift; hidden when OSK/
  modal consumes input appropriately.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Implement visual tokens/background/HUD/hint bar/glass helpers; restyle Media Bar/Home vertical rail + navigation/touch; restyle Game Detail, Login/user picker + modals; restyle remaining shell surfaces; add final XMB icon assets (SVG+PNG+license) + registry/procedural fallback; update CMake asset install; extend host tests; update shell AGENTS/README notes if behavior/asset paths change |
| `playos-refdistro` | Rebuild `playos-shell`/images and verify packaged assets + rootfs/device screenshot evidence; no product/renderer/package-dependency changes |
| `playos-spec` | This sprint (reviewed implementation-ready); update any architecture/shell notes only if behavior/asset paths change; Result/roadmap at close-out |
| `playos-memorymap` | Close-out: STATUS row, shell/graphics module docs/recipes, any new gotchas (keep `08-gotchas.md` under 14k tokens); run `check-map.sh` |

No changes to `playos-platform-api`, `playos-compositor`, `playos-init`, `playos-runtime`,
`playos-samples`, `playos-tools`, or graphics stacks.

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S60-T1 | Build shared visual foundation: theme-derived glass/wave/background helpers, top status HUD (full/compact/off, real fields only, refresh from display API, thermal warning), bottom controller-hint bar, safe-area layout tokens; preserve reduce-motion/idle policy | `playos-shell` | not started |
| S60-T2 | Restyle Home/Media Bar to vertical icon rail + right content shelves/cards with eased focus, new Up/Down category + Left/Right item navigation, touch hit-testing, updated hint bar; restyle Game Detail hero with existing metadata/actions | `playos-shell` | not started |
| S60-T3 | Restyle Login/user picker as XMB-style profile cards (Create New User/users/Guest/active marker) and restyle Manage/Recolour/Delete/OSK/Add User/Power modals; preserve S21 behavior/data/hints; no fictional metadata | `playos-shell` | not started |
| S60-T4 | Restyle Settings/Network/System/Power/Time/About/Gallery/Recovery/Installer to shared visual system (safe areas, glass cards, headers, hints, HUD) without functional/layout regressions; verify Recovery/Installer no-GL path | `playos-shell` | not started |
| S60-T5 | Add final original icon set under `assets/xmb/icons/` (SVG+256px PNG+LICENSE/README) for category/user/action registry + procedural fallback for every icon; update CMake install patterns; add/extend headless tests for registry/fallback/theme tokens | `playos-shell` | not started |
| S60-T6 | Verification: host build + all ctests, packaged asset/rootfs check, rebuild/deploy shell to Ally, capture 1080p screenshots for all surfaces/themes/reduce-motion/status modes, test user/power/OSK/manage/game launch/update/recovery flows, measure interaction frame time (~60 fps) + idle ~8fps/no busyloop; fix regressions and record evidence | `playos-shell`, `playos-refdistro` | not started |
| S60-T7 | Close-out: Result with screenshot/perf/flow evidence and parked human checks, pins (`PLAYOS_SHELL_COMMIT`/`PLAYOS_SPEC_COMMIT`), roadmap/STATUS/memory-map notes, `check-sprints.sh` + `mdbook build` + `check-map.sh` | `playos-spec`, `playos-refdistro`, `playos-memorymap` | not started |

---

## Acceptance Criteria (exit)

1. **Visual system:** Home/Library, Game Detail, Login/user picker, Settings, Network,
   System, Power, Time, About, Gallery, Recovery and Installer share the XMB-inspired PlayOS
   visual language (themed navy wave/glow background, frosted glass, cyan focus accents, top
   status HUD, bottom controller-badge hint bar) using **PlayOS** branding only; no
   `OpenXMB`, Steam/EmuDeck/Xbox/Game Pass or Sony-derived names/icons; all five themes
   (`blue/dark/high-contrast/oled/midnight`) and accent choices remain readable and styled.
2. **Home/Media Bar:** left vertical rail shows the five existing categories with final
   icons/labels; right content area shows existing item rows/shelves (Games groups/search/
   favorites included); Up/Down changes category, Left/Right moves item, L1/R1 category,
   A/B/SELECT/touch semantics preserved with smooth easing; reduce-motion disables motion.
3. **Login/user picker:** XMB-style profile cards for Create New User, existing users and
   Guest with active-profile marker; A sign-in, X Manage, L1/R1 browse, START Power (Rest/
   Restart/Turn Off confirm), B back (switch mode), Add User OSK + colour + delete-with-data
   manage flow all work; no auto-login/linked-service/last-active fictional fields.
4. **Game Detail + other screens:** Game Detail hero/info/action layout uses existing
   title/version/description/playtime/last-played/size/favourite data and works (A launch,
   Y favourite, B back/terminate); Settings/Network/System/Power/Time/About/Gallery/
   Recovery/Installer remain functionally unchanged with consistent headers/safe areas/
   glass/hints and no overlap.
5. **Status HUD:** top strip honors `status_bar_mode` Off/Compact/Full; full shows PlayOS
   wordmark, clock/date, network state/SSID, battery %, performance-profile name, refresh rate
   only when available, signed-in user, thermal warning only when elevated; compact shows
   clock/battery/network; no fabricated wattage; temperature data remains accessible.
6. **Icons:** final original icon set (required registry: games/settings/network/system/
   power/profile/guest/add-user/sleep/restart/shutdown/search/sort/launch/favorite/screenshot)
   committed as SVG+256px PNG with license/README, installed in target rootfs and loaded on
   device and from repo assets; procedural fallback renders every icon if a file is missing;
   headless test covers registry/fallback/theme derivation.
7. **Performance/quality:** 1920×1080 interaction transitions reach 60 fps target with frame
   p95 <16.7 ms measured on Ally; idle stays ~8 fps/low CPU with no continuous full-rate
   animation; reduce-motion static; no new compiler warnings; C99/no hot-loop allocation/no
   hardcoded pixels; shell host tests (existing 7 + new) all pass.
8. **Regression/evidence:** all existing shell flows verified on the Ally (launch/return,
   user switch/add/guest/manage/power, update check, screenshot, settings/theme persistence,
   network screen, recovery/installer smoke) with screenshots/logs; package/rootfs contains
   updated assets; no changes outside allowed repos; `check-sprints.sh`, `mdbook build`,
   `check-map.sh` clean; Result filled and pins/roadmap/STATUS updated.

---

## Test Strategy

- **Host (Layer 1):** `playos-shell` configure/build with `-DBUILD_TESTS=ON`; all 7 existing
  ctests + new headless tests for icon registry/fallback, theme/tokens/status-HUD formatting,
  and navigation/layout math; run with repo-relative assets and with assets hidden/renamed to
  prove procedural fallback; static check for forbidden branding/strings and no new warnings.
- **Host/QEMU visual smoke (Layer 4):** build shell; launch under host Wayland/emulator if
  available (`PLAYOS_DEBUG_SCREEN=...` for screens) and capture representative screenshots;
  QEMU smoke for shell boot/render if available (TCG path is slow; record).
- **Device (ROG Ally, Layers 5–6):** rebuild `playos-shell` package and deploy via
  `playos-dev` hot-swap or rebuilt dev image; capture 1080p screenshots of Home (each
  theme/accent), Login picker, Manage/Power modals, Library/Games/search/empty, Game Detail,
  Settings tabs, Network, System, Power, Time, About, Gallery, Recovery/Installer; verify
  controller navigation (virtual gamepad via devd `input`/`seq` and/or owner), touch hit
  regions where applicable, reduce-motion, status modes Off/Compact/Full, and all existing
  flows; measure `playos-dev bench`/compositor fps + idle CPU (~8 fps idle baseline) and
  interaction frame p95; inspect `/data/log/shell-stderr.log` for errors/warnings.
- **Packaging:** rebuild shell/assets and verify `output/ally/target/usr/share/playos-shell/
  assets/xmb/icons` and `rootfs.squashfs` contain SVG/PNG/license; production debug sweep
  unchanged.
- **Docs/spec:** `tools/check-sprints.sh`, `mdbook build`, `playos-memorymap/tools/check-map.sh`.

---

## Risks

| Risk | Mitigation |
|---|---|
| Animated waves keep shell at full-rate idle, regressing battery/idle policy | Animate only in busy/input/transition windows; static frame at idle and reduce-motion; verify idle ~8 fps/CPU via bench/logs; keep `media_bar_busy` semantics |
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

**Closed:** TBD at close-out.
