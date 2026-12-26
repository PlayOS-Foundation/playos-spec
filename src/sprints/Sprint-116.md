# Sprint 116 — Lucide Icon Pack and Appearance Icon-Pack Switch

**Goal:** Vendor a Lucide Icons subset for the Settings category cards, the 16 shell
icons and the media-bar category icons, make it selectable next to the existing PlayOS
glyphs, and expose the choice in Settings → Appearance as a persisted per-profile option.

**Primary outcome:** the shell renders Lucide SVG icons (from
`assets/xmb/icons/lucide/`) when the Lucide pack is selected, keeps the original PlayOS
icon assets intact, and Settings → Appearance has an **Icon pack** row that switches
between `Lucide` and `PlayOS` and survives a shell/profile reload.

**Status:** ✅ Done (2026-12-26) — implemented and verified on the ROG Ally (dev image `0.3.49`).

**Sequencing:** Follow-up to [Sprint 60](Sprint-60.md)/[Sprint 76](Sprint-76.md) (icon
registry + SVG rasterizer) and [Sprint 115](Sprint-115.md) (Settings hub card icons). Touches
`playos-shell` (assets, registry, icon loader, Settings UI/persistence, tests), `playos-spec`
(close-out) and `playos-memorymap` (STATUS/pins); `playos-refdistro` only for the shell pin
and Ally dev image verification. No kernel/runtime/init/platform-api/IPC change.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-shell playos-spec playos-memorymap playos-refdistro; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read, in this order:
`playos-shell/AGENTS.md`,
`playos-shell/src/icon_registry.c/.h`, `src/shell_icons.c/.h`, `src/shell_svg.c`,
`src/screen_settings.c` (`settings_draw_area_icon`, Appearance tab draw/update),
`src/settings.c/.h` (profile store, `apply_to_shell`, `capture_store`,
`build_profile_json`, `parse_profile_fields`), `assets/xmb/icons/README` and
`assets/xmb/icons/LICENSE`, and [Sprint 76](Sprint-76.md).

### State of the world (condensed — still authoritative)

- **Icon pipeline:** `shell_svg.c` rasterizes SVG to straight-alpha RGBA8 via vendored
  PlutoVG/PlutoSVG; `shell_icons.c` caches 256×256 textures per icon id, loads
  `assets/xmb/icons/<name>.svg` (installed path `/usr/share/playos-shell/assets/xmb/icons/`,
  repo-relative fallback), then PNG → legacy `assets/media_bar/icons/<name>.png` →
  procedural glyph; drawing tints the texture with the caller's colour. Because tinting
  multiplies RGB, monochrome SVGs must rasterize white (PlayOS SVGs use white fills;
  Lucide SVGs need `currentColor` replaced with `#ffffff` — `currentColor` renders black).
- **Registry:** `icon_registry.c` holds the 16 `SHELL_ICON_*` descriptors and their paths;
  `test_icons.c` asserts names, paths, PNG/SVG presence, category mapping and the license.
  `shell_icons_draw_category_icon()` maps the 5 theme slots through the registry.
- **Settings category icons:** `settings_draw_area_icon()` in `screen_settings.c` draws 9
  procedural glyphs by area index (Display, Appearance, Audio, Controller & Input,
  Bluetooth, Performance & Power, Network, Storage, System & Updates); hub cards call it
  with 48u centred (S115).
- **Settings store:** per-profile `struct shell_settings` in `settings.c`
  (`/data/profiles/<id>/settings/settings.json`), version 1, JSON with theme/accent/font/
  status bar/reduce motion/UI sounds/text scale/status items/favorites. `settings_apply()`
  applies loaded fields to shell globals (like `shell_font_apply`), `capture_store()` copies
  live globals back, `build_profile_json()` writes them, and `parse_profile_fields()`
  validates strings. Legacy one-value files exist for older keys only.
- **Appearance tab today:** cursor rows 0 palette, 1 accent, 2 status bar, 3–7 status
  items, 8 reduce motion, 9 UI sounds, 10 waves & stars, 11 text size, 12 Font dropdown.
  `settings_appearance_cursor` max is 12; draw uses `toggle_y + step * N`.
- **Lucide assets:** `assets/xmb/icons/lucide/` now holds 21 pinned Lucide SVGs
  (`2f44fd7ca3943a86f73de4416ab316c8261eb232`) plus `LICENSE` (ISC + Feather MIT note).
  `assets/media_bar/icons/LICENSE` already records Lucide and 4 legacy PNGs.
- **Ally state:** dev image `0.3.47` is current; S115 hub/icons verified.

### Gotchas that will cost hours

- **`currentColor` rasterizes black.** Replace it with `#ffffff` in every vendored Lucide
  SVG; `test_svg.c` asserts rasterized pixels have white RGB and visible alpha.
- **Pinned source only.** Fetch Lucide SVGs at the commit recorded in
  `assets/xmb/icons/lucide/LICENSE`; do not pull `main` or hand-edit paths.
- **Installed vs repo paths.** Icon files are installed under
  `/usr/share/playos-shell/assets/` by the shell CMake `install(DIRECTORY assets/ ...)`;
  hot-swapping only the shell binary does **not** add new assets on a device running an
  older image — deploy with `playos-dev deploy <binary> --assets <target assets dir>` or
  apply a new image.
- **Pack switch caches:** `shell_icons.c` must cache PlayOS and Lucide textures separately
  (or invalidate on switch); `icon_registry.c` owns the global pack state as pure C so
  `test_settings` can link it without raylib. `settings.c` calls
  `icon_registry_set_pack()` in `apply_to_shell()` and reads the live pack in
  `capture_store()`.
- **Default pack:** fresh/unsaved profiles default to `"lucide"`; invalid stored values
  fall back to Lucide. The existing PlayOS assets remain untouched and selectable as
  `"playos"`.
- **Appearance row count:** adding row 13 needs the cursor clamp (`*cursor < 13`), the
  draw row (`toggle_y + step * 11`), and the update branch (Left = PlayOS, Right = Lucide,
  A toggles) in `screen_settings.c`; do not break the Font dropdown overlay (row 12).
- **Fallbacks:** if a Lucide SVG fails to rasterize, `settings_draw_area_icon()` falls
  through to the procedural PlayOS glyph and `shell_icons_draw_icon()` falls back to the
  PlayOS asset/PNG/procedural chain — never a blank box.
- **License compliance:** ship `assets/xmb/icons/lucide/LICENSE` with the assets;
  `assets/` is installed wholesale by CMake (no separate license dir needed).
- **Tests:** `test_settings` links `icon_registry.c` now; `test_svg` checks all 21 Lucide
  SVGs rasterize non-empty with white strokes; `test_icons` checks mappings/assets/license/
  pack clamp and default; keep `-Wall -Wextra` clean.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 116 — Lucide Icon Pack and Appearance Icon-Pack Switch.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-116.md, then
playos-shell/AGENTS.md, icon_registry.c/.h, shell_icons.c/.h, shell_svg.c,
screen_settings.c (settings_draw_area_icon, Appearance tab), settings.c/.h and
assets/xmb/icons/README.

WORK ISOLATED: implement only in playos-shell (vendored Lucide subset + license, pure
registry pack state and Lucide mappings, pack-aware SVG loader, Appearance Icon pack row,
settings persistence, tests). playos-spec and playos-memorymap are read-only except
coordinator close-out S116-T5. Do not change kernel/runtime/init/platform-api IPC or
remove the existing PlayOS icons.

DELIVERABLE: assets/xmb/icons/lucide/ (21 pinned Lucide SVGs with #ffffff strokes + LICENSE),
icon_registry pack APIs/mappings, shell_icons pack-aware cache + named Lucide draw,
Settings → Appearance "Icon pack" row switching Lucide/PlayOS with persistence, Settings
category cards + shell/media icons rendering from the selected pack, host tests
(settings/icons/svg) green and Ally verification.
```

---

## Decisions locked

1. **Vendor a pinned Lucide subset** in `assets/xmb/icons/lucide/` (commit
   `2f44fd7ca3943a86f73de4416ab316c8261eb232`): `monitor`, `palette`, `volume-2`,
   `gamepad-2`, `bluetooth`, `zap`, `wifi`, `hard-drive`, `settings`, `layout-grid`,
   `user`, `user-round`, `user-plus`, `moon`, `rotate-cw`, `power`, `search`,
   `arrow-down-up`, `play`, `heart`, `camera`; normalize `currentColor` → `#ffffff`;
   ship `LICENSE` (ISC + Feather MIT note). Keep existing `assets/xmb/icons/*.svg|png`
   and `assets/media_bar/icons/*` untouched.
2. **Pack selection lives in pure `icon_registry`:** `SHELL_ICON_PACK_PLAYOS` /
   `SHELL_ICON_PACK_LUCIDE`, `icon_registry_set_pack/pack`, Lucide name mappings for the
   16 `SHELL_ICON_*` ids and the 9 Settings areas, and Lucide path builder
   (`assets/xmb/icons/lucide/<name>.svg`); default **Lucide**. Invalid names rejected.
3. **Loader cache per pack:** `shell_icons.c` keeps separate PlayOS/Lucide texture caches,
   adds a named Lucide cache + `shell_icons_draw_lucide()` (returns 0 so callers can fall
   back), and `shell_icons_draw_icon()` resolves Lucide → PlayOS asset → PNG → legacy →
   procedural fallback. Media-bar category icons follow the pack via the same registry
   mapping.
4. **Settings category icons:** `settings_draw_area_icon()` renders the mapped Lucide SVG
   at `size * 1.15` when the Lucide pack is active; on raster failure it falls back to the
   existing procedural glyphs. S115's centred 48u layout is unchanged.
5. **Appearance option:** add row 13 **Icon pack** (`Lucide` / `PlayOS`) to Settings →
   Appearance; Left selects PlayOS, Right selects Lucide, A toggles; cursor bound becomes
   13; persists per profile as `"icon_pack":"lucide"|"playos"` in
   `/data/profiles/<id>/settings/settings.json`; default `lucide`; invalid stored value
   falls back to default; `settings_apply()` applies the pack on load.
6. **Scope:** shell-only; no runtime/kernel/IPC changes; shell pin + Ally dev image
   verification; production image rebuild parked; no headset/audio relation.

---

## Design

- Assets: `playos-shell/assets/xmb/icons/lucide/*.svg` (21 files) + `LICENSE`.
- `icon_registry.c`: `k_lucide_icons[16]`, `k_lucide_settings[9]`, pack global default
  `SHELL_ICON_PACK_LUCIDE`, path builder rejects names outside `[a-z0-9-]` / length ≥40.
- `shell_icons.c`: `s_textures[2][SHELL_ICON_COUNT]`, `s_attempted[2][...]`, named cache
  (`LUCIDE_CACHE_MAX 40`), `load_lucide_texture()`, `shell_icons_draw_lucide()`.
- `screen_settings.c`: Lucide branch in `settings_draw_area_icon()`; Appearance row 13
  drawn with `draw_toggle_row(..., toggle_y + step * 11.0f, cursor == 13)`; update branch
  sets pack, calls `settings_mark_dirty(s)`, plays the move tone.
- `settings.h/.c`: `char icon_pack[16]` in `struct shell_settings`; default `lucide`;
  JSON read/write; `apply_to_shell()` → `icon_registry_set_pack()`; `capture_store()` →
  live pack.
- Tests: `test_icons` (default Lucide, mappings, 21 Lucide files, license, bad-name reject,
  pack clamp), `test_svg` (all 21 rasterize visible and white), `test_settings` (default
  Lucide applied, playos persisted per-profile and restored on load); `test_settings` links
  `src/icon_registry.c`.

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-shell` | Vendor 21 Lucide SVGs + LICENSE; registry pack state/mappings/paths; pack-aware icon loader + named Lucide draw; Settings category Lucide rendering; Appearance Icon pack row + persistence; tests/CMake |
| `playos-spec` | Close-out Result, roadmap/SUMMARY/STATUS registration |
| `playos-memorymap` | Close-out STATUS row/evidence, pins, parked checks |
| `playos-refdistro` | Shell pin bump; rebuild Ally dev image and verify on device |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S116-T1 | Vendor pinned Lucide subset + LICENSE; normalize strokes to #ffffff; registry pack state, mappings and Lucide paths; `test_icons`/`test_svg` coverage | `playos-shell` | done |
| S116-T2 | Pack-aware `shell_icons` caches + named Lucide draw; settings category Lucide rendering with procedural fallback; media-bar/shell icon resolution follows pack | `playos-shell` | done |
| S116-T3 | Appearance row 13 Icon pack (Left PlayOS / Right Lucide / A toggle) + settings.json `icon_pack` persistence/load/default; `test_settings`; host build zero warnings | `playos-shell` | done |
| S116-T4 | Build Ally dev image with Lucide assets; deploy/verify on device: hub Lucide vs PlayOS screenshots, Appearance row toggle + persisted `icon_pack`, shell/topbar icons, clean normal boot; shell pin bump | `playos-shell`, `playos-refdistro` | done |
| S116-T5 | Close-out: Result write-up, roadmap/SUMMARY/STATUS, pins, parked checks | `playos-spec`, `playos-refdistro`, `playos-memorymap` | done |

---

## Acceptance Criteria (exit)

1. `assets/xmb/icons/lucide/` contains the 21 pinned SVGs (strokes `#ffffff`) and
   `LICENSE`; existing PlayOS icon assets remain unchanged; `test_svg` proves every Lucide
   SVG rasterizes non-empty with white pixels.
2. `icon_registry` exposes pack state (default Lucide), 16 shell-icon Lucide mappings, 9
   Settings-area Lucide mappings and path builder; `test_icons` verifies assets, mapping
   coverage, license, path safety and pack clamp.
3. Settings → Controller & Input/Appearance hub cards and other shell icons show Lucide
   icons when Lucide is active, and revert to the existing PlayOS icons when PlayOS is
   selected; raster failure falls back to procedural/PlayOS without blank boxes.
4. Settings → Appearance shows an **Icon pack** row (Lucide/PlayOS); D-pad/D-pad-L/R/A
   changes it and `"icon_pack"` persists per profile and is restored on load
   (`test_settings` covers default lucide, playos round-trip); Font dropdown/row layout and
   cursor bounds remain valid.
5. Shell host `ctest` passes (settings/icons/svg included), zero new warnings, no changes in
   runtime/init/platform-api/kernel; Ally dev image builds and normal boot verified with
   Lucide/PlayOS screenshots; pins/STATUS/roadmap updated.

---

## Test Strategy

- **Host (`ctest`):** `test_icons` (mappings/assets/license/pack), `test_svg` (21 Lucide
  rasters), `test_settings` (default Lucide applied; playos persisted/restored), full shell
  suite + screen-wiring.
- **QEMU:** not required (shell-only; kernel/runtime untouched).
- **On device (ROG Ally):** hot-swap shell + assets to verify Settings hub Lucide vs PlayOS
  screenshots, Appearance Icon pack row toggle, persisted `icon_pack`, topbar/other shell
  icons; then final image (0.3.48) normal boot with assets present; restore normal state.
- **Not claimed:** production image rebuild; visual review of every shell screen with Lucide
  (covered by registry/fallback and key screens); QEMU boot (unchanged).

---

## Risks

| Risk | Mitigation |
|---|---|
| Lucide `currentColor` rasterizes black | Normalize to `#ffffff`; `test_svg` asserts white pixels |
| Missing assets on hot-swapped device | Use `deploy --assets` or a new image; final image includes `assets/xmb/icons/lucide` |
| Pack switch leaves stale textures | Separate caches per pack; global pack state in pure registry |
| Appearance row 13 overlaps/breaks Font dropdown | Keep row spacing/panel bounds as tested; device screenshot; cursor bound 13 |
| Broken SVG or missing file blanks an icon | Procedural/PlayOS fallback chain; loader returns 0 on failure |
| License/attribution missing | `LICENSE` shipped with Lucide folder; `test_icons` checks it |
| Scope creep into icon redesign elsewhere | Only mappings + pack switch; no other UI changes |

---

## Result

**Closed:** 2026-12-26 — implemented in `playos-shell` `25568bf` + `929f0f4` and verified on the
ROG Ally dev image `0.3.49` (active slot a).

- **Assets:** 33 pinned Lucide SVGs at commit `2f44fd7ca3943a86f73de4416ab316c8261eb232`
  under `assets/xmb/icons/lucide/` (monitor, palette, volume-2, gamepad-2, bluetooth, zap,
  wifi, hard-drive, settings, layout-grid, user, user-round, user-plus, moon, rotate-cw,
  power, search, arrow-down-up, play, heart, camera, server, monitor-play, audio-lines, tv,
  film, circle-play, list-video, headphones, download, cloud, cast, store) with
  `currentColor` normalised to `#ffffff` so the shell's texture tinting works, plus
  `LICENSE` (ISC + Feather MIT). Existing PlayOS SVGs/PNGs and `assets/media_bar/icons`
  are untouched.
- **Registry/loader:** `icon_registry` owns the pure pack state (default `Lucide`), the 16
  shell-icon Lucide mappings and the 9 Settings-area mappings, plus safe Lucide path
  building; `shell_icons` keeps separate PlayOS/Lucide texture caches, a named Lucide cache,
  `shell_icons_draw_lucide()` (returns 0 on raster failure) and the full fallback chain
  (Lucide → PlayOS SVG → PNG → legacy → procedural). Media-bar/shell icons follow the pack.
- **Settings category icons:** `settings_draw_area_icon()` renders the mapped Lucide SVG at
  `size * 1.15` (centred 48u card layout from S115 preserved) with procedural fallback.
- **All-screen extension (`929f0f4`):** media tiles (`media_draw_icon_shape`: All Media →
  layout-grid, Plex → server, YouTube → monitor-play, Spotify → audio-lines, Twitch → tv,
  Jellyfin → film, Captures → camera) and subcards (Resume → circle-play, Watchlist →
  list-video, Audio & HDR → headphones); network cards (`network_draw_card_icon`: Downloads →
  download, Cloud Saves → cloud, Remote Play → cast); library sidebar/search/download
  (`library_draw_download_icon` → download, `library_draw_drive_icon` → hard-drive,
  `library_draw_search_icon` → search); home tiles (`home_draw_apps_icon` → layout-grid,
  `home_draw_store_icon` → store) all follow the icon pack with the existing procedural
  fallback when Lucide rasterisation fails. The level-fill battery glyph stays procedural
  because it encodes charge percent; navigation chevrons stay line art.
- **Appearance option:** new row 13 **Icon pack** (`Lucide` / `PlayOS`); Left selects
  PlayOS, Right selects Lucide, A toggles; cursor bound updated to 13; persisted per
  profile as `"icon_pack":"lucide"|"playos"` in the profile settings store (default
  `lucide`, invalid falls back to default) and applied via `icon_registry_set_pack()` on
  load through `settings_apply()`.
- **Host tests:** shell CTest **27/27** — `test_icons` (Lucide mappings/21 base assets/
  license/bad-name rejection/pack clamp), `test_svg` (all 33 Lucide SVGs rasterize visible
  and white), `test_settings` (default Lucide applied; PlayOS persisted per profile and
  restored on load), screen-wiring green, zero new warnings.
- **Ally evidence:** hot-swapped target shell + assets on 0.3.47: Settings hub rendered
  Lucide icons (monitor/palette/volume-2/gamepad-2/bluetooth/zap/wifi/hard-drive; topbar
  Lucide guest/settings); Appearance showed **Icon pack Lucide**; toggling to **PlayOS**
  persisted `"icon_pack":"playos"` and the hub returned to the original procedural icons;
  toggling back persisted `lucide` and Lucide returned. All-screen extension hot-swap
  screenshots: Media (Lucide layout-grid/server/monitor-play/audio-lines/tv/film/camera and
  circle-play/list-video/headphones subcards), Network (wifi/download/cloud/cast), Library
  (search + download + sidebar), Home (store/layout-grid). Final `0.3.49` boots normal
  (slot a, shell SHA matching target, 34 Lucide files installed under
  `/usr/share/playos-shell/assets/xmb/icons/lucide`, profile `icon_pack=lucide`, no bind
  mount, no debug override, scene `users`, physical controller, BT stack 3 daemons, power 1).
- **Parked:** production image rebuild/lint; QEMU boot check (shell-only, kernel/runtime
  unchanged); per-screen Lucide visual review beyond Settings hub/topbar/Appearance (fallback
  chain and registry tests cover the rest); future extra icons beyond the 21-icon subset.
