# PlayOS Post-MVP Roadmap

> Features added only after the core console lifecycle (v0.1.0 MVP) is stable and shipped.  
> **Cross-references:** [roadmap.md](roadmap.md) §Post-MVP, [architecture.md](architecture.md) §22

Each item is listed with its motivation, dependencies, and rough priority tier.

---

## Tier 1 — Near-Term (v0.2.x)

These features are most commonly requested and have direct dependencies on shipped MVP components.

### Media Bar Shell UI (withdrawn LVGL plan)
**Sprint:** [Sprint 28](sprints/Sprint-28.md) / [Sprint 29](sprints/Sprint-29.md)
**Status:** The LVGL port in [Sprint 18](sprints/Sprint-18.md) is superseded by
[ADR-0014](adr/ADR-0014-shell-ui-media-bar.md). The shell stays on raylib and
adopts a cross-media-bar layout with an original PlayOS palette and icons.
**Scope:** category rail, item column, focus transitions, wave background, and
the conversion of all six shell screens; no widget toolkit and no LVGL in the
shell.
**Depends on:** ADR-0006 (raylib); the Sprint 17 OSK is unchanged in the overlay.
**Out of scope:** `rcore_playos.c`, the game ABI, the overlay OSK.

### Wi-Fi (`playos-net`)
**Sprint:** [Sprint 16](sprints/Sprint-16.md) (`playos-net`)
**Motivation:** Users need network access for future store downloads, cloud saves, and updates.  
**Stack:** `wpa_supplicant` + `dhcpcd` (D-Bus-free) via a trusted `playos-net` bridge — no NetworkManager, no iwd  
**Scope:** Connect to WPA2/WPA3 networks; Wi-Fi settings screen in shell  
**Depends on:** Networking enabled in kernel config (deferred in MVP)  
**Options:** See [networking options](sprints/network-options.md) for the D-Bus trade-off and the D-Bus-free `wpa_supplicant` alternative.

### OTA System Updates + `playos-tools` Staging Helper
**Motivation:** [Sprint 11](sprints/Sprint-11.md) ships the *offline* A/B update engine (signed `.playosb` → inactive slot → `boot.json` → rollback) but no delivery path. The ROG Ally has no Wi-Fi in MVP, so updates arrive by sneakernet: download on a workstation, stage to USB/SD, copy into `/data/updates/`. No network is required to *apply* an update — network only affects how the bundle is *delivered*.
**Two phases:**
1. **`playos-tools` host helper (works now, no on-device Wi-Fi):** a workstation CLI that downloads a signed `.playosb`, verifies its signature, and stages it to USB/SD for copy into `/data/updates/`. This closes the delivery gap immediately after Sprint 11 without touching the Ally's network stack.
2. **On-device download (after `playos-net`):** the shell's "Check for Update" downloads the bundle over Wi-Fi directly into `/data/updates/`, reusing Sprint 11's `ApplyUpdate` IPC and `boot.json` contract unchanged — the update engine itself needs no modification.
**Depends on:** Sprint 11 (A/B update engine + `/data/updates/*.playosb` contract — MVP); phase 2 additionally depends on Wi-Fi (`playos-net`).
**Sprint:** Phase 2 (on-device download) is allocated to [Sprint 23](sprints/Sprint-23.md) — GitHub Releases as the source, discovery + download in `playos-init`, manual check only. Phase 1 remains an optional standalone `playos-tools` host-helper task for sneakernet staging.

### Touch + On-Screen Keyboard (OSK)
**Motivation:** The ROG Ally touchscreen is currently inert (no `wl_touch` forwarding), and every text-entry flow (Wi-Fi passphrase, search, save naming, profiles) needs a keyboard.  
**Stack:** Touch for first-party clients through `playos-platform-api`'s evdev backend; touch/pointer via the Wayland seat (`wl_pointer`/`wl_touch` + `wlr_scene` hit-testing) and `zwp_text_input_v3` for foreign Wayland clients. The OSK is rendered by the overlay and driven over `playos_overlay_v1`. See ADR-0013.
**Scope:** Touch reaches the focused surface (`GetTouchPosition`); a single system OSK is invokable by both the shell and games and delivers `commit_string` to the focused client.  
**Depends on:** MVP input API stable; Sprint 7 overlay architecture; Sprint 8 gamepad-input precedent.  
**Sprint:** [Sprint 17](sprints/Sprint-17.md)

### SSH Developer Mode (Dropbear)
**Motivation:** Developers need remote access for debugging without a physical serial connection.  
**Policy:** SSH is present only in Developer Mode, which requires explicit user opt-in. Not enabled by default. Absent from retail builds.  
**Stack:** Dropbear — small SSH server  
**Login shell (open decision):** Dropbear itself has no BusyBox dependency, but an interactive SSH session `exec`s the user's login shell read from `/etc/passwd`. Production has no `/bin/sh` (BusyBox `ash` is removed — `security-model.md` §11, `Sprint-12.md` S12-T7), so Developer Mode must supply a shell one of two ways: (1) ship a minimal standalone shell (`mksh` or `dash`) for the debug account, or (2) run Dropbear with a forced command in `authorized_keys` (e.g. `command="playos-support"`) so no interactive shell is ever spawned. Option 1 preserves a normal debug shell; option 2 keeps the smallest trusted surface. **Decision deferred** until Developer Mode ships — record the chosen approach here when settled.  
**Depends on:** Wi-Fi

### Input Service (`playos-input`)
**Motivation:** Controller remapping, gyroscope support, haptic feedback, multi-controller assignment.  
**Scope:** Dedicated service abstracts raw evdev; exposes logical mappings; supports profiles  
**Replaces:** Direct evdev reading in `playos-platform-api`  
**Depends on:** MVP input API stable

### Full Suspend/Resume
**Motivation:** Battery life on portable device; lid-close expected behavior  
**Scope:** Full S3 or s2idle suspend; reliable resume without display artifacts  
**Blockers:** AMD AMDGPU suspend/resume on the ROG Ally requires validated kernel + firmware path. Do not ship until confirmed stable (no corrupted display on resume, no GPU hang).  
**Depends on:** AMD P-state + firmware validation

### Rear Buttons and Special Buttons
**Motivation:** ROG Ally has macro/custom buttons not mapped in MVP  
**Scope:** Map to logical PlayOS actions or user-configurable macros via `playos-input`  
**Depends on:** `playos-input` service

---

## Tier 2 — Medium-Term (v0.3.x)

### Dedicated Audio Service
**Motivation:** Multiple simultaneous audio owners (shell notifications over game music), Bluetooth audio, per-application volume  
**Stack:** PipeWire or a custom lightweight mixer  
**Scope:** Shell sound effects play over game audio; overlay audio feedback; notification sounds  
**Replaces:** Direct ALSA exclusivity in MVP  
**Depends on:** Stable lifecycle events

### Bluetooth
**Motivation:** Wireless controllers, headsets, keyboards  
**Stack:** BlueZ (minimal config — no A2DP profile unless combined with audio service)  
**Depends on:** `playos-net` (shares kernel network stack), audio service (for BT audio)

### Screenshots and Screen Recording
**Motivation:** Share game moments  
**Stack:** wlroots `wlr-screencopy` protocol for capture; encode with `ffmpeg` or similar  
**Policy:** Game must opt-in or be allowed by PlayOS policy (no silent capture)  
**Depends on:** Compositor update to expose `wlr-screencopy` to trusted clients

### Vulkan Support (RADV / ANV)
**Motivation:** Modern games use Vulkan; future game store requires Vulkan support  
**Stack:** Mesa RADV (AMD); Mesa ANV (Intel)  
**Scope:** Add RADV to the ROG Ally Buildroot config; add Vulkan WSI path to the Raylib backend or expose raw Vulkan surface to games  
**Depends on:** MVP graphics stack stable; no compositor ownership change needed

### NVIDIA Backend (Nouveau + NVK + Zink)
**Motivation:** Extend the Sprint 13 portability proof (PCI enumeration + `playos-platform-api` backend abstraction) to a third vendor. NVIDIA's *open-source* stack is musl-compatible, unlike the proprietary userspace, which is glibc-only and off-limits for PlayOS (ADR-0003 musl).  
**Stack:** Nouveau (in-kernel DRM/KMS) + Mesa NVK (Vulkan) + Zink (GL/GLES on Vulkan); signed GSP firmware for Turing+ (redistributable via linux-firmware).  
**Scope:** Add a `nouveau` DRM/KMS + NVK + Zink Buildroot config and a third `libplayos` backend variant. Requires the wlroots **Vulkan** renderer (current renderer is GLES2/EGL, and Nouveau's Gallium GL is weak — NVK→Zink is the mature path).  
**Depends on:** Vulkan Support (RADV / ANV) landing first, so the wlroots Vulkan renderer and WSI path exist; Sprint 13 backend abstraction proven on Intel.  
**Note:** Deferred past Sprint 13 deliberately — Intel (`i915`) is the cheapest portability proof, and Nouveau power/reclocking maturity lags `amdgpu`, a real battery concern for a handheld.

### PPSSPP (PSP) Emulator Sample via libretro
**Motivation:** Ship a real PSP ISO game as a Sample Application, launched from `playos-shell` through a libretro PPSSPP core — a strong end-to-end proof of the sample/shell/SDK story using a real, redistributable game payload.  
**Stack:** libretro PPSSPP core (`ppsspp_libretro`) — GPLv2, `hw_render=true`, requires OpenGL ES ≥ 2.0, `needs_fullpath=true`, plus its asset pack (`ppge_atlas.zim`, `lang/`, `flash0/`; redistributable, not a BIOS).  
**Scope:** A libretro frontend shipped as a `bin/game` sample that hands off the GL context to the core, feeds input through the `libplayos` controller ABI, and maps save data to `/data/saves/<game-id>/`.  
**Dependency to resolve:** GL-context hand-off. Raylib's `PLATFORM_PLAYOS` backend (`rcore_playos.c`) owns the EGL/GLES context; the frontend must either expose that context (small additive change) or drive raw EGL/GLES + `libplayos` directly, bypassing raylib for this one sample. This is a libretro requirement, not a raylib limitation — emulator frontends sit on raw GL, not a game library.  
**Depends on:** Stable game ABI (raylib backend + `libplayos`), SDK build profile that can cross-compile the libretro frontend, and the context-exposure decision above.

### VRR and HDR
**Motivation:** ROG Ally display supports high refresh rates; future external displays may support VRR/HDR  
**Stack:** DRM VRR (`drm_connector.vrr_capable`); KMS HDR metadata  
**Depends on:** AMD DC VRR support stable in chosen kernel version

### Game Developer SDK (`playos-sdk`)
**Sprint:** [Sprint 15](sprints/Sprint-15.md) (Game Developer SDK)
**Motivation:** Third parties can't build a PlayOS game today without running Buildroot. The game ABI requires musl (not glibc) and links the musl builds of `libplayos` (and `libraylib`), which only exist inside the Buildroot tree. A self-contained SDK lets developers compile on a regular x86_64 Ubuntu host and ship a runnable game.  
**Stack:** Prebuilt `x86_64-buildroot-linux-musl` toolchain + `libplayos`/`libraylib` headers and static libs + a CMake toolchain file / `pkg-config` files. An Alpine Linux (musl-only) base image is a natural foundation: it already emits musl binaries natively, so the SDK only needs to add `libplayos`/`libraylib`.  
**Scope:** Downloadable tarball (or container image) that turns standard `gcc`/`cmake` on an x86_64 Ubuntu host into a single `bin/game` + `manifest.json` + `assets/` artifact. Binary must be musl-linked (static where possible) and target x86_64.  
**Testing story:** Because graphics/input/audio come from raylib (already cross-platform) and only the thin `libplayos` surface is PlayOS-specific, the SDK should expose three build profiles so developers can test without hardware: (1) `device` — musl + `PLATFORM_PLAYOS` raylib backend + real `libplayos` (evdev), the shipped artifact; (2) `desktop` — native `gcc` + raylib's default desktop backend (X11/Wayland on Linux, Win32/GLFW on Windows) + a host `libplayos` shim that maps keyboard/gamepad to the controller ABI and no-ops lifecycle, so the game runs in a normal desktop window; (3) `emulator` — run the device build inside the PlayOS QEMU/container image for high-fidelity testing. The `libplayos` `stub` backend (`PLAYOS_BACKEND=stub`) already exists as the seed for the desktop shim.  
**Depends on:** Versioned public Platform API (MVP); stable game ABI (Raylib backend + `libplayos` ABI)

### LVGL Shell UI Spike
**Motivation:** Assess whether [LVGL](https://lvgl.io/) v9 can build a resolution-adaptive, controller-first shell UI inside the existing raylib-backed shell, without replacing `rcore_playos.c` or the game ABI.  
**Status:** Bounded spike only — **not** a planned shell rewrite. The recommended path is LVGL rendering to a raylib-managed texture (`flush_cb` → `glTexSubImage2D`), keeping raylib as the Wayland/EGL/vsync owner.  
**Decisive factors:** no native gamepad indev (custom evdev→`LV_KEY_*` glue), 32-bit color/endianness matching, dirty-area sub-rect uploads for 60 fps, and no Buildroot package (vendor under `playos-shell/external/lvgl`).  
**Sprint:** [Sprint 22](sprints/Sprint-22.md)

---

## Tier 3 — Long-Term (v1.0+)

### Cloud Saves and User Accounts
**Motivation:** Save portability across devices; online game library; a single platform identity for Marketplace access and Online Gaming Services.  
**Identity model:** Local profiles ([Sprint 21](sprints/Sprint-21.md)) are the offline identity; each can be linked to a **PlayOSUniverse account** (`playos-cloud`) that unlocks Marketplace and Online Gaming Services (matchmaking, multiplayer, friends, cloud saves).  
**Contract:** [Part XV — PlayOSUniverse](playosuniverse.md): device-code registration (primary) + on-device login (secondary), sealed refresh tokens per profile, scoped session tickets so games never receive raw account credentials.  
**Implementation:** [Sprint 25](sprints/Sprint-25.md) — P1 accounts/linking; cloud saves (P3), leaderboards (P4), achievements (P5), online play (P6) follow.  
**Depends on:** Wi-Fi (`playos-net`, Sprint 16), local profiles (Sprint 21), `playos-cloud` backend, and the Sprint 12 game sandbox.  
**Self-hosting:** PlayOSUniverse / `playos-cloud` services are **self-hostable by design** — every hosted feature has a documented self-hosted deployment, and no feature may require a single central provider (accounts, cloud saves, matchmaking included).

### Store Integration and Download Manager
**Motivation:** Users install games from a store without manual file transfer  
**Scope:** Browse, download, install, update games (purchases later; v1 free only)  
**API addition:** `playos_store.h` for store query and install progress — specified in [Part XII — Store Client Surface](store-client.md)  
**Depends on:** Wi-Fi, signed `.gpk` packages ([Part X](package-format.md)), [Part XI](marketplace.md)

### Signed `.gpk` Content Packages
**Motivation:** Integrity verification and atomic installation of games  
**Format:** Signed container with: `manifest.json`, binary, assets, content hash tree — specified in [Part X — Package Format (`.gpk`)](package-format.md); schemas `gpk-header-v1.json`  
**Replaces:** Plain directory installs  
**Depends on:** Manifest signing (Sprint 12 foundations), the `.playosb` container pattern (Sprint 11)

### Marketplace (`playos-marketplace`)
**Motivation:** A content-economy layer for publishing, discovering, installing, and updating PlayOS applications, games, themes, and developer content; multiple store sources (official, community, OEM, private, LAN) rather than a single hard-coded store.  
**Assessment:** See [Sprint 19 — Marketplace Assessment](sprints/Sprint-19.md) — complete; the follow-on chapters now exist. The repo is currently an empty stub; its docs referenced "Part X — Package Format" and "Part XI — Cloud and Marketplace", which are now authored here.  
**Contracts:** [Part X](package-format.md) (`.gpk`), [Part XI](marketplace.md) (catalog, multi-store, entitlements, publishing, hosting), [Part XII](store-client.md) (client surface), [Part XIII](store-tooling.md) (tooling & publishing CLI).  
**Implementation:** [Sprint 24](sprints/Sprint-24.md) — Marketplace v1 (P1 tools + P2 on-device client).  
**V1 boundary:** Free-content catalog and install only — no payments, DRM, or launch entitlement gating beyond device-local integrity-protected records (HMAC with a per-device key). Account-scoped entitlements are a later phase gated on PlayOS Network account linking (see [Sprint 21](sprints/Sprint-21.md)); v1 stays free and device-local.  
**Depends on:** Wi-Fi (`playos-net`), SDK (Sprint 15), manifest signing (Sprint 12), atomic-install pattern (Sprint 11), the worker-process pattern (Sprint 14.5), and internet download machinery (Sprint 23).  
**Self-hosting:** stores are **self-hostable** — a store can be run by communities, OEMs, or individuals — consistent with the marketplace golden rules and the multiple-store-sources model above (no single hard-coded store).

### Native Media & Native Browser Clients
**Motivation:** Run Spotify, YouTube, YouTube Music, and a lightweight **Native Browser** as controller-first PlayOS apps launched from `playos-shell`, without reopening the musl-only (ADR-0003) or ALSA-only (ADR-0007) decisions. This is **distinct** from the never-planned "browser-based shell" below — it is a set of *launched PlayOS-native apps*, not a rewrite of the shell.  
**Assessment:** See [Sprint 20 — Native Media & Native Browser Client Strategy](sprints/Sprint-20.md) (refreshed 2026-12-31 with a native-browser foundation). Verdict: **viable as a post-MVP native-app direction** — Spotify via `librespot`/`spotifyd`, YouTube and YouTube Music via `mpv`+`yt-dlp`, and a **Native Browser as a PlayOS SDK app (`com.playos.browser`) embedding WPE WebKit** (`wpebackend-fdo` buffers composited in the app's PlayOS render loop; Cog-on-Wayland is the fallback and would require amending ADR-0013). Netflix is **out of scope** (Widevine is glibc-only, proprietary, and Google-licensed); Chromium/CEF/Electron/X11 stay rejected.  
**Foundation (already present):** game sandbox (S12), Wi-Fi/DHCP/DNS (S16), pointer/touch + OSK text entry (S17, ADR-0013), TLS via libcurl/OpenSSL/ca-certificates + SNTP clock (S23/ADR-0017), Mesa 26.3.2/EGL/GL/Vulkan, SDL3 framework (S129), and the desktop-hosted session profile for host development (`playos session`, S135).  
**Foundation gaps (BF-1…BF-8 in Sprint 20):** physical **keyboard/mouse input API** in `libplayos` (+ raylib/SDL3 PlayOS backends), OSK→web-text bridge, WPE WebKit packaging/size/license proof on musl (Buildroot has the packages but none are enabled; system fonts missing), web-content sandbox decision (kernel `CONFIG_USER_NS` is off; bubblewrap not installed), storage/downloads + Media-screen app mapping, session dev harness, TLS/CA verification for libsoup3/GnuTLS, and 1080p software-decode measurement (no hardware video decode; no ffmpeg in the image). A partial host-only spike ran 2026-12-31 (see Sprint 20 "Spike results"): WPE musl deps + configure + 2206 objects compiled cleanly, 237 MB deps-only target delta, libsoup3/GnuTLS HTTPS verified with the image CA bundle, sandbox/USER_NS and decode reference recorded; the full WPE link, embed probe and input probe remain parked.  
**Recommended posture:** treat as a post-MVP native-app strategy; optionally run the bounded host-only spike in Sprint 20 before any implementation sprint. A browser implementation sprint should start only after BF-1/BF-3/BF-4/BF-8 are settled.

### Agent-Native SDK, Game Recipes and Generated-Game Acceptance
**Motivation:** AI agents (and automation) should be able to create, modify, verify and
ship PlayOS games from a compact machine contract: a bounded SDK context, documented
error/check codes, a per-project `AGENTS.md`, an SDK MCP server, headless preview capture,
declarative game recipes with seeded procedural asset/level generators, and one
deterministic acceptance verdict.  
**Sprints:** [Sprint 130 — Asset, Audio and Localization Pipeline](sprints/Sprint-130.md)
(**done 2027-01-01**), [Sprint 137 — Agent-Native SDK Surface](sprints/Sprint-137.md)
(**done 2027-01-01**), [Sprint 138 — Game Recipes and Procedural Content Kit](sprints/Sprint-138.md)
(**done 2027-01-01**),
[Sprint 139 — Generated-Game Acceptance Kit](sprints/Sprint-139.md) (**done
2027-01-01**), and [Sprint 131 — Crash Reporting, Diagnostics and Support
Bundles](sprints/Sprint-131.md) (optional; implementation-ready reviewed 2027-01-01).  
**Recommended order:** S130 (done 2027-01-01) → S137 (done 2027-01-01; context/explain,
project `AGENTS.md`, `playos mcp`, `session --screenshot`) → S138 (done 2027-01-01; recipes,
`recipe.valid`, `raylib-recipe`, `playos asset generate`) → S139 (done 2027-01-01;
acceptance tier; S131 remains optional for crash/report tooling, implementation-ready
reviewed 2027-01-01).  
**Depends on:** existing CLI/check/test/report contracts (S91/S122/S123/S128), the
desktop-hosted session (S135) for headless verification, and the asset/localization rules
(S130). No OS image/runtime/ABI change.

### Delta Updates (Games and System)
**Motivation:** Reduce download size for incremental game and system updates  
**Stack:** `casync` or `bsdiff` or a PlayOS-specific delta tool  
**Depends on:** Store integration, A/B system updates (MVP)

### Multiple Local User Profiles
**Motivation:** Family devices; per-user settings, saves, screenshots, and progress — isolated from each other like PlayStation console profiles.  
**Spec:** [Sprint 21 — Multiple Local User Profiles](sprints/Sprint-21.md) — implementation-ready (2026-12-15): PlayStation-style boot user picker ("Who's using this console?") with sign-in to an existing user, unlimited Add User (OSK name + colour, no PIN/age/account restrictions), and ephemeral Guest; **path-scoped profiles** (single `playos-game` Linux identity + `PLAYOS_PROFILE_ID` env + profile-scoped Landlock), per-profile `/data/profiles/<profile-id>/{saves,cache,screenshots,settings}/`, per-user vs system settings split, shared `/data/games`, one-time `.migrated-v1` migration, reserved `linked_account_id`.  
**Depends on:** Storage layout stable (MVP), Sprint 12 sandbox (data-driven path policy).

### External Display Profiles
**Motivation:** Docking station or TV output; ROG Ally supports USB-C DisplayPort  
**Scope:** Output detection via hotplug; resolution/refresh profile selection; orientation  
**Depends on:** Compositor output management (MVP compositor handles hotplug)

### Telemetry (Opt-In Only)
**Motivation:** Understand crash patterns and device health  
**Policy:** Explicit user opt-in required. No telemetry in builds where the user has not consented. Anonymous only.  
**Scope:** Crash reports, game launch/exit events, performance metrics  
**Depends on:** Wi-Fi, user accounts

### Performance Overlay (In-Game HUD)
**Motivation:** Show FPS, GPU/CPU usage, temperatures while gaming  
**Scope:** Compositor renders a lightweight HUD overlay above the game  
**Depends on:** Overlay architecture (MVP)

---

## Post-MVP Feature Dependencies

```
Wi-Fi
    └── SSH Developer Mode
    └── Dedicated Audio Service (BT)
    └── Bluetooth
    └── Cloud Saves
    └── Store + Download Manager
    └── OTA System Updates (on-device download)

Store + Download Manager
    └── Signed .gpk Packages
    └── Delta Updates

Input Service
    └── Rear Buttons
    └── Gyroscope
    └── Haptics

Audio Service
    └── Bluetooth Audio
    └── Notifications over Games

Suspend/Resume
    └── (requires AMD firmware validation — not a feature dependency)
```

---

## Items Never Planned

These are explicitly out of scope for PlayOS, even post-MVP:

- General-purpose Linux desktop environment
- X11 / Xwayland
- Browser-based shell or WebAssembly runtime
- Multi-GPU or hybrid-graphics rendering
- Running multiple games simultaneously
- Cloud gaming (streaming from remote server)
- Custom GPU driver or OpenGL implementation

---

## Flags raised 2026-09-26

- **Marketplace app packaging/signing/update — an ADR is required before implementation.** The
  A/B `.playosb` engine (Sprint 11) updates the *system*; per-app install, update, integrity and
  signatures are a separate design with their own trust questions.
- **`playos-input` scope grows** (see its entry above): with keyboard and mouse first-class on PC,
  and text entry as a platform API, this service becomes the home for cross-client input policy
  rather than only devices.
- **TLS availability to verify** before the marketplace relies on it: OpenSSL should already be in
  the image because `wpa_supplicant`'s WPA3 support pulls it in, but that is an inference, not a
  measurement.
