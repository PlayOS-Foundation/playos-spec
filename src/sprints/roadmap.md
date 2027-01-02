# PlayOS Roadmap

> This document defines the MVP exit criteria and sprint delivery plan.  
> Sprint documents contain the executable work packages: acceptance criteria, key tasks, and test strategy.

---

## MVP Definition

The first meaningful PlayOS MVP is complete when all of the following are true on physical ROG Ally hardware:

| # | Criterion |
|---:|---|
| 1 | ROG Ally boots directly from UEFI into PlayOS |
| 2 | Linux kernel + initramfs are available as a UEFI-bootable EFI artifact |
| 3 | `playos-init` runs as PID 1 |
| 4 | `playos-compositor` permanently owns DRM/KMS and the Wayland session |
| 5 | `playos-shell` remains alive as the persistent controller-first UI |
| 6 | Compositor uses wlroots with AMDGPU, DRM/KMS, GBM, EGL, and Mesa |
| 7 | Shell renders through Wayland using the Raylib PlayOS backend |
| 8 | Shell and sample game consume the public `playos-platform-api` C ABI |
| 9 | Trusted launch, lifecycle transport, and compositor-control remain internal to `playos-runtime` |
| 10 | Shell requests game launch; `playos-init` spawns and supervises it |
| 11 | Compositor waits for game's first valid frame before switching foreground |
| 12 | Game renders with hardware acceleration and receives controller input |
| 13 | Reserved System button returns to PlayOS UI and backgrounds/pauses the game |
| 14 | Resume returns to the same running game without restarting it |
| 15 | Game outputs audio through ALSA |
| 16 | Clean exit and crash both return safely to the existing shell |
| 17 | Games and saves persist on a separate ext4 partition |
| 18 | System image is immutable |
| 19 | Recovery mode usable without accelerated graphics |

---

## Sprint Plan

| Sprint | Title | Primary Outcome |
|---:|---|---|
| [0](Sprint-0.md) | Build and UEFI Foundation | Reproducible Buildroot factory boots a minimal PlayOS EFI image in QEMU/OVMF |
| [1](Sprint-1.md) | `playos-init` and Minimal Boot Supervision | Real `playos-init` as PID 1 with versioned private control IPC skeleton |
| [2](Sprint-2.md) | Compositor Skeleton and Wayland Session | Minimal wlroots compositor with a Wayland session and one trusted fullscreen client |
| [2.5](Sprint-2.5.md) | Cross-Sprint Audit Remediation | All Sprint 1-2 audit findings resolved; bit-identical `make setup` from `versions.lock` |
| [3](Sprint-3.md) | ROG Ally Kernel and Device Bring-Up | Reliable USB boot, essential ROG Ally devices working, first Platform API input contract |
| [4](Sprint-4.md) | AMDGPU and Native DRM/KMS | Compositor permanently owns the Ally display via AMDGPU and DRM/KMS |
| [5](Sprint-5.md) | Raylib-Powered PlayOS Shell | Hardware-accelerated Raylib shell consuming the public PlayOS Platform API |
| [5.5](Sprint-5.5.md) | Shell → Raylib 6.0 Migration | Same controller-first shell rendered through Raylib 6.0 via a custom Wayland/EGL backend |
| [5.6](Sprint-5.6.md) | ReposCleanUp | `playos-init` and `playos-shell` become first-class repos, cloned and pinned by `make setup` |
| [6](Sprint-6.md) | Persistent Storage and Game Discovery | Persistent ext4 storage, Platform API paths, shell-visible game discovery |
| [7](Sprint-7.md) | Game Launch, Lifecycle, System Button, and Overlay | Complete console lifecycle: launch, overlay, background, resume, crash recovery |
| [8](Sprint-8.md) | ALSA Audio | Reliable ALSA audio with safe public controls across lifecycle transitions |
| [9](Sprint-9.md) | Power, Battery, Thermal, and Suspend Foundations | Safe power behavior exposed through a restricted public Platform API |
| [9.5](Sprint-9.5.md) | Display Brightness Control | Settings → Display brightness gauge writes the backlight through `/sys/class/backlight` |
| [10](Sprint-10.md) | Installer and Internal-Disk Deployment | Tested installation path from removable media to ROG Ally internal SSD |
| [11](Sprint-11.md) | Immutable Images and A/B Updates | Signed, atomic A/B system updates with automatic rollback |
| [11.5](Sprint-11.5.md) | Pivot-to-Squashfs Boot and A/B Validation | Initramfs pivots into a read-only squashfs slot; 3-strike rollback verified on QEMU + Ally |
| [11.6](Sprint-11.6.md) | Developer SSH (Dropbear) + Minimal Wired Network Bring-Up | USB-C Ethernet SSH (key auth) for on-device debugging; full Wi-Fi stays Sprint 16 |
| [12](Sprint-12.md) | Security Hardening | Hardened boundary between public Platform API, trusted runtime control, and games |
| [13](Sprint-13.md) | Intel Expansion | Architecture and Platform API backend portable to Intel graphics |
| [13.6](Sprint-13.6.md) | Gamepad Identifier Database (SDL mappings) | Embed SDL_GameControllerDB so known pads map correctly via bus/vendor/product/version |
| [13.7](Sprint-13.7.md) | Live-USB / Installer Image Consolidation | Two per-target images (dev + prod) each boot live to shell and install to internal disk via a Settings action (runtime installer handoff, Option B) |
| [14](Sprint-14.md) | Production Readiness | Signed preview release with versioned public Platform API |
| [14.5](Sprint-14.5.md) | Shell-Owned Install Progress | The install runs inside the shell: one engine (`libplayos-install`) + a supervised screen-less worker, progress/completion/errors drawn by the shell, standalone installer kept as the no-shell fallback |
| [15](Sprint-15.md) | Game Developer SDK | Self-contained `playos-sdk` (musl toolchain + `libplayos`/`libraylib`) with device/desktop/emulator testing |
| [16](Sprint-16.md) | `playos-net` (Wi-Fi) | D-Bus-free Wi-Fi (`wpa_supplicant` + `dhcpcd` + `playos-net` bridge) driven through `playos-runtime` |
| [17](Sprint-17.md) | Touch Input + On-Screen Keyboard (OSK) | Touch end-to-end (compositor → raylib backend) plus a reusable system OSK |
| [18](Sprint-18.md) | LVGL Shell UI (themed) | Full LVGL widget-layer shell UI with Dark/Blue themes; raylib drawing path retired after on-device validation |
| [19](Sprint-19.md) | Marketplace Assessment (Post-MVP) | Assessment and spec-first sequencing only — no marketplace code |
| [20](Sprint-20.md) | Native Media & Native Browser Client Strategy (Post-MVP) | Assessment of native Spotify/YouTube/YouTube Music clients and a PlayOS-native browser app (WPE WebKit embed; foundation BF-1…BF-8) — Netflix out of scope — **assessment refreshed 2026-12-31; host-only spike partially executed 2026-12-31** (deps/configure/2206 musl objects, 237 MB target delta, libsoup3/GnuTLS HTTPS verified; full WPE link + embed/input probes parked) — **parked 2027-01-01** (native-browser implementation not scheduled; pick up BF-1…BF-8 + remaining spike steps when funded) |
| [21](Sprint-21.md) | Multiple Local User Profiles | Path-scoped console profiles: per-profile saves/settings/screenshots, shared games, `PLAYOS_PROFILE_ID` + profile-scoped Landlock |
| [22](Sprint-22.md) | LVGL Shell UI Spike (Post-MVP) | Gated LVGL-via-raylib texture spike with controller navigation + go/no-go — no shell port |
| [23](Sprint-23.md) | Internet Update Delivery (GitHub Releases) | Signed manifest + HTTPS download into the existing A/B engine; manual check, `playos-init`-owned |
| [24](Sprint-24.md) | Marketplace v1 P2: Device Store Client | On-device store worker, verify lib, `playos_store.h`, default hosted store + LAN install/update/uninstall — **done 2026-12-27** (P1 S93; P2 worker/verify/API/init/images + Ally E2E; shell UI is S119) |
| [25](Sprint-25.md) | PlayOSUniverse P1 (accounts, registration, linking) | Device-code + on-device account linking, sealed tokens, scoped session tickets per Part XV |
| [26](Sprint-26.md) | Public Website Rewrite + SignUp/SignIn | Product-focused `playos-foundation` site (no sprint content) + frontend-only auth pages |
| [27](Sprint-27.md) | Identity Backbone (OIDC / Keycloak reference) | Self-hosted Keycloak reference: `playos` realm, Admin/Player/Publisher roles, social IdPs, `playos-web` + `playos-device` clients |
| [28](Sprint-28.md) | PlayOS Media Bar Core (Cross-Media-Bar Shell UI) | Raylib-only shell with a category rail, item column and wave background; Games experience native |
| [29](Sprint-29.md) | Media Bar Completion (Settings, Network, System, Recovery, Installer) | Convert the remaining shell surfaces; touch, polish and on-device acceptance |
| [30](Sprint-30.md) | Dev Companion (`playos-devd` + `playos-dev`) | Dev-only service + CLI/MCP for verified hot-swap, screenshots, logs and bench |
| [31](Sprint-31.md) | Network A/B Update via Dev Companion (dev-only) | Deliver a dev-signed rootfs to an installed dev Ally over SSH through init's A/B engine; kernel/EFI stay on USB — **complete 2026-12-06** (dev-only) |
| [32](Sprint-32.md) | Shell Interaction & Feedback Polish | One toast path with screenshot thumbnails, shared focus treatment, reduce motion, optional private UI sounds |
| [33](Sprint-33.md) | Information Surfaces (Status Bar, About, Game Detail) | Full/Compact/Off status modes with clock/Wi-Fi/battery, About build identity, playtime/last-played/size |
| [34](Sprint-34.md) | Robust Flows and Empty/Error States | Distinct empty/working/unsupported/failed states, humanised update reasons, installer and recovery polish |
| [35](Sprint-35.md) | Games Library Organization (Groups and Search) | Favorites, Recently Played and All Games groups plus OSK search over the Games column |
| [36](Sprint-36.md) | Theme and Per-Category Accent System | High-contrast and OLED palettes, auto/fixed category accents, live Appearance previews |
| [37](Sprint-37.md) | Versioned Settings Store | One atomic `/data/config/settings.json` v1 with migration from every legacy file |
| [38](Sprint-38.md) | Screenshot Gallery | Rail-less newest-first gallery from System with lazy thumbnails, viewer and confirmed delete |
| [39](Sprint-39.md) | Galaga PSP Sample Port (local-only) | Render-to-texture port of the PSP sample for local Ally testing; never committed or shipped — **complete 2026-12-05** (human input/audio check parked) |
| [40](Sprint-40.md) | HDMI Hotplug Safety and Display Output Policy | Per-output lifecycle fix plus Mirror / Only External display choice in Settings → Display — **complete 2026-12-05** (runtime deploy) |
| [41](Sprint-41.md) | Dev Companion: Device Control Ops | display/config/games/slots/log filters so device state is scriptable |
| [42](Sprint-42.md) | Dev Companion: Deploy, Discovery and Visual Workflow | compositor/overlay hot-swap, deploy --all, discovery beacon, burst/region/baseline screenshots |
| [43](Sprint-43.md) | Input Injection and Automated Test Harness | uinput gamepad/keyboard, sequences and a suite runner — **complete 2026-12-06** |
| [44](Sprint-44.md) | Dev Companion: Observability and Transport | crash triage, richer perf, raw/resumable uploads, low-rate screen stream |
| [45](Sprint-45.md) | Device Farm and CI | targets/labels/locks, test --all, self-hosted CI runner |
| [46](Sprint-46.md) | Network Kernel/EFI Updates (ADR-gated) | boot-chain A/B over SSH after the ADR; QEMU first, USB recovery |
| [47](Sprint-47.md) | System Time and a Trustworthy Clock | Kernel RTC, non-blocking SNTP in init, floor file, one status contract, suspend-safe |
| [48](Sprint-48.md) | Wi-Fi Profiles That Survive | Saved key reused on reconnect and boot; retry instead of one-shot auto-connect; forget |
| [49](Sprint-49.md) | Time Zone Selection with Real DST | IANA zones in Date & Time, tzdata in the image, manual entry in local time |
| [50](Sprint-50.md) | Galaga Arcade Polish (local-only) | Launch, pause/options, persistence, interpolation, CRT scanlines, additive lighting and feedback for the local Galaga port; never committed or shipped — **implemented 2026-12-08** |
| [51](Sprint-51.md) | Galaga Cabinet Pass (local-only) | CRT curvature/vignette/glow, score roll-up, warp-in, power transitions, hit-stop, hi-score table and attract loop; never shipped |
| [52](Sprint-52.md) | Endless Assault Mode (local-only) | Free-roaming vertical shooter mode for the local Galaga port; never shipped |
| [53](Sprint-53.md) | METracker PSP Tracker Sample Port (1080p) | Portable PlayOS sample: PSP tracker UI at 1080p, raylib AudioStream tracker playback, lifecycle-safe — **complete 2026-12-16** (T1–T9; automated Ally checks verified; human feel/audio/background checks parked) |
| [54](Sprint-54.md) | Raylib GLSL 330 Shader Compatibility on GLES 3.0 | Translate desktop GLSL 330 vertex/fragment shaders to ES 3.00 in PlayOS raylib; one EGL/GLES3 backend — **complete 2026-12-17** (T1–T8; Ally + emulator verified) |
| [55](Sprint-55.md) | Graphics Stack Enablement (OpenGL 4.6, GLES 3.2, Vulkan 1.3) | Image ships/exposes desktop GL via EGL/GLVND, Vulkan loader + RADV, GLES 3.2; sandbox allowlist updated — **complete 2026-12-17** (T1–T6; host, QEMU and Ally root+sandboxed verified) |
| [56](Sprint-56.md) | PlayOS Game Window Contract and Reference GL/Vulkan Clients | Normative WSI contract plus raw GLES/GL46/Vulkan reference samples on the existing compositor — **complete 2026-12-17** (T1–T6; sandboxed Ally verification) |
| [57](Sprint-57.md) | Renderer-Agnostic SDK Core (Platform + Graphics Stacks, Raylib Optional) | Layered SDK: libplayos + graphics stack in core, raylib under optional frameworks — **done 2026-12-17** |
| [58](Sprint-58.md) | Raylib Framework Variants: GLES 3.0 (default) and Desktop OpenGL 4.3 | Optional raylib framework targets ES3 (unchanged) or desktop GL 4.3 core via distinct lib/pkg-config — **done 2026-12-18** |
| [59](Sprint-59.md) | Graphics SDK Tooling, Starter Templates and End-to-End Consolidation | Host SPIR-V helper, starter templates, capability/migration docs, full lane regression and close-out — **done 2026-12-18** |
| [60](Sprint-60.md) | PlayOS Shell and Login Visual/Interaction Polish (XMB-inspired) | XMB-inspired visual system, vertical rail, profile-card login, hero detail, top HUD/hints, final icons + procedural fallback — **implemented 2026-12-18** |
| [61](Sprint-61.md) | Screenshot Albums | Per-profile screenshot albums, X Albums menu, START Move, OSK create/rename, delete returns screenshots to root — **done 2026-12-18** |
| [62](Sprint-62.md) | Performance Metrics Contract and Frame Telemetry | One versioned schema on existing stderr logs; dev-gated PERF records from shell/compositor, optional header-only SDK helper, golden-vector formulas + methodology |
| [63](Sprint-63.md) | Dev Companion Profiling, Tune/Monitor and Baseline Compare | Real multi-role bench/perf, game logs, downloadable profile reports, `tune`/`monitor`, suite thresholds, baseline compare |
| [64](Sprint-64.md) | Benchmark Workloads and Regression CI | `bench-full` over shell/raylib/GL/Vulkan samples, full baseline, periodic device-bench workflow, benchmarking docs + external-tool policy — **done 2026-12-23** (host + Ally; QEMU schema/CI dispatch parked) |
| [65](Sprint-65.md) | Opt-In Profiling Image and Deep Diagnostics | Separate profiling defconfig with kernel perf events + perf/strace/gdbserver/glmark2/fio/iperf3/stress-ng, fixed launch presets, SSH cookbook |
| [66](Sprint-66.md) | Optional On-Device Performance HUD | Dev-gated overlay HUD (FPS, 1% low, p95, sparkline, GPU/CPU) from a compositor snapshot, sized by screen fractions; after S63 soak |
| [67](Sprint-67.md) | Faster CI Image Builds (Caching, ccache and Dev-Channel Split) | Buildroot ccache + host/target stamp caching, self-hosted builder route, dev-v* channel split — **implemented 2026-12-18** (warm Ally dev 15m05s/prod 13m36s/Intel 18m27s; target-cache pilot gated off) |
| [68](Sprint-68.md) | OpenXMB UI Kit and Design Tokens | Shared `xmb_ui`/`xmb_layout`/`xmb_tokens` replace duplicated Home/Users chrome with visual parity and host tests |
| [69](Sprint-69.md) | Home, Game Library and Library Model Split | Explicit `SCREEN_LIBRARY` screen, pure `home_model`/`library_model`/`cover_registry`, provider seam for placeholder library data |
| [70](Sprint-70.md) | Shell Navigation, State and Parsing Hygiene | One `shell_switch_screen` path, owned screen state with resets, single host-tested JSON utility, fix fallback fd leak |
| [71](Sprint-71.md) | OpenXMB Network, System and Power Panels; Retire Legacy Media Bar | OpenXMB Network/System/Power screens with full parity; delete hidden `g.legacy` Media Bar path; rename theme/background helpers |
| [72](Sprint-72.md) | Classic Screens Token and Chrome Convergence | One `shell_tokens.h` palette/type/layout source and shared chrome/background across classic/Recovery/Installer screens |
| [73](Sprint-73.md) | Per-Scene Shell Performance Attribution and Baselines | Optional `scene` on shell `PERF` windows, devd/CLI scene reporting, shell-scenes profiling suite + Ally baseline |
| [74](Sprint-74.md) | Shell Residual Polish and Warning Cleanup | Modal typography/theme convergence, stale comments and warning-free shell build |
| [75](Sprint-75.md) | SDF Vector Primitives for Shell UI | Analytic SDF shader for rounded rects/capsules, circles/rings/arcs; exact thin strokes and smooth curves |
| [76](Sprint-76.md) | SVG Asset Rasterization and Texture Cache | Vendored PlutoVG/PlutoSVG CPU rasterizer, cached straight-alpha SVG icon textures with PNG/procedural fallback |
| [77](Sprint-77.md) | Vector Renderer Evaluation Spike: NanoVG and nanovgXC | Timeboxed GLES3/RLGL evaluation, measurements, ADR-0022 GO/NO-GO and adoption trigger |
| [78](Sprint-78.md) | Stitch-to-Shell Implementation Pipeline and OpenXMB Consistency | Stitch playbook/screen contract, wiring checker, Settings OpenXMB parity, Store placeholder and verification/gap register |
| [79](Sprint-79.md) | Shell Typography Scale, Readable Small Type and Status HUD Icons | Central text scale + user Text Size setting, visible small-type floor, larger status HUD icons/text |
| [80](Sprint-80.md) | Appearance Font Family Selector | Bundled font-family registry, per-profile Font setting + Appearance dropdown, live face reload |
| [81](Sprint-81.md) | Shell Screen Transition Framework | Shared transition state machine/compositor; veil fade fallback + snapshot crossfade/slide/push; input lockout and reduce-motion bypass |
| [82](Sprint-82.md) | Screen Transition Choreography and Motion Polish | Directional top-level slides, Home sub-screen push/reverse, contextual veil fades, device frame-budget verification |
| [83](Sprint-83.md) | Linux 7.4 Kernel Upgrade | Pin kernel 7.4 with matching headers and enforced hash, migrate the five kernel configs, validate QEMU/emulator/Ally and A/B updates |
| [84](Sprint-84.md) | Buildroot and Graphics Stack Refresh | Bump the Buildroot pin to the 2026-12 master snapshot (Mesa 26.3.2, linux-firmware 20261124, wlroots 0.20.2, wayland-protocols 1.50, wpa 2.12.2, curl 8.24.0) on kernel 7.4 and validate all targets |
| [85](Sprint-85.md) | Agent Build, Validation and Release Skill | Author and dry-run verify a maintained `playos-build-release` skill for the distribution build/test/pin/tag-release loop |
| [86](Sprint-86.md) | Device Profile Contract and Schema | Make per-device profiles a normative, versioned, machine-validated contract with capability/action ids, merge/fallback rules and CI validation — **done 2026-12-25** |
| [87](Sprint-87.md) | Build-Time Profile Export and Image Selection | Validate/export the selected profile at build time, install it read-only in every target image and assert the installed profile in CI — **done 2026-12-25** |
| [88](Sprint-88.md) | Runtime Device Profile Loader and Public Device API | Load the installed profile in `libplayos`, expose stable device/capability/input/display API, merge with probes and report identity in init status — **done 2026-12-25** |
| [89](Sprint-89.md) | Consumer Migration, Hardware Quirks and Profile Diagnostics | Migrate compositor/shell/overlay/libplayos input and quirks to the profile contract; add read-only diagnostics and QEMU/Ally validation — **done 2026-12-25** |
| [90](Sprint-90.md) | SDK Truth, Documentation and Agent Surface | Correct stale SDK docs/skills/templates, add generic SDK skill and lightweight SDK validation CI — **done 2026-12-26** |
| [91](Sprint-91.md) | Unified `playos` CLI and Project Scaffolding | Add stdlib `playos` CLI: templates/new/validate/build/run/test/doctor with JSON and exit-code contracts — **done 2026-12-26** |
| [92](Sprint-92.md) | Reproducible Standalone SDK Distribution and Versioning | Build/extract/verify a versioned standalone SDK bundle with manifest, checksums and release publication — **done 2026-12-26** |
| [93](Sprint-93.md) | Deterministic `.gpk` Packaging, Signing and Store Tooling | Implement spec `.gpk` package/verify/inspect, static store tools and publish v1 — **done 2026-12-26** |
| [94](Sprint-94.md) | SDK Device Deploy, Run and Log Loop | Add dev-only atomic game deploy/run/log integration to devd/playos-dev and SDK CLI; retire manual tar/SSH |
| [95](Sprint-95.md) | SDK Developer Content, API Cookbook and Agent Integration | Rich `raylib-2d-starter`, updated quickstart + cookbook/API-reference/porting/CI/troubleshooting docs, C++ header check, refreshed sample/skills/agent-path — **done 2026-12-28** |
| [96](Sprint-96.md) | ROG Ally ASUS WMI/Armoury Enablement and Firmware Power Profiles | Enable 7.4 ASUS WMI/Armoury drivers and map PlayOS power profiles to platform_profile + EPP |
| [97](Sprint-97.md) | ROG Ally Suspend/S0i3 and MCU Wake | Enable suspend/AMD PMC S0i3 plus Ally MCU handling; make Sleep/resume and clock verification work on hardware |
| [98](Sprint-98.md) | ROG Ally Battery Care, TDP and Display Controls | Battery charge limit, PPT/TDP presets and panel overdrive via Armoury sysfs, init IPC and Settings UI |
| [99](Sprint-99.md) | ROG Ally Bluetooth (MT7922) Radio and Controller Support | Enable MT7922 Bluetooth, private trusted D-Bus + minimal BlueZ/playos-bt and controller pairing UI — **done 2026-12-26** |
| [100](Sprint-100.md) | ROG Ally DRM Panic Diagnostics | Enable AMDGPU DRM panic screen on the Ally panel with visual proof and no production debug triggers — **done 2026-12-26** |
| [101](Sprint-101.md) | PlayOSUniverse On-Device Registration and Dedicated Account Screen | Create player-only accounts on the Ally (accountd + Keycloak service account + daemon/libplayos + OSK wizard) and redesign Account as a dedicated OpenXMB screen with visible inline button labels |
| [102](Sprint-102.md) | Shared Durable Store for Global and Per-Profile Persistence | Harden global/profile persistence with one shared C99 store: checksummed envelope, atomic generations, quarantine/recovery, locking, modes, migration and fault-injection tests |
| [103](Sprint-103.md) | Public PlayOSUniverse Identity Exposure and Web Registration | Expose the identity stack (Keycloak + BFF + accountd) on a public HTTPS origin on a Hetzner Cloud VPS (DNS/ACME), wire GitHub Pages Sign Up/Sign In/Activate to it, and complete public registration safely |
| [104](Sprint-104.md) | SDL3 Framework Runtime in Buildroot and Target Images | Ship SDL3 3.4.20 + FreeType/libpng/libwebp/zstd/opus/opusfile/libunibreak as shared, PlayOS-configured framework libraries in all five x86_64 images, size-bounded and image-asserted — **Phase 1 (framework)** |
| [105](Sprint-105.md) | SDK SDL3 Framework Export and Meson Cross-Build Support | Export SDL3 + dependency closure as `sdk/frameworks/sdl3` (SDK-relative pkg-config, header-only cglm), add Meson cross-build support and an SDL3 starter template — **Phase 1 (framework)** |
| [106](Sprint-106.md) | PlayOS–SDL3 Bridge and Framework End-to-End Validation | Reusable `playos_sdl` bridge (libplayos input → SDL virtual gamepad, lifecycle, fullscreen/storage defaults) + sandboxed SDL3 validation on emulator and Ally — **Phase 1 (framework)** |
| [107](Sprint-107.md) | Taisei SDK Build and PlayOS Game Bundle | SDK-only musl build of upstream Taisei Project (`gl33`) packaged as a self-contained `/data/games/org.taisei-project.taisei` bundle; no distribution change — **Phase 2 (port)** |
| [108](Sprint-108.md) | Taisei PlayOS Integration, Verification and SDL Porting Playbook | Controller-only input, lifecycle, fullscreen, per-profile storage and sandbox audit verified on Ally + emulator; reusable SDL3 porting playbook — **Phase 2 (port + SDK integration)** |
| [109](Sprint-109.md) | PlayOSUniverse Cloud Service Scaffold and Postgres Service Pattern | Ticket-verifying Go service kit (JWKS/tenant/Postgres per-service DB/migrations/rate limit), backup discovery and self-host guide — **done 2026-12-25** |
| [110](Sprint-110.md) | PlayOSUniverse P4 Leaderboards and High Scores | Tenant-scoped leaderboards service: signed board definitions, best-score API (top-N/around-me), Postgres storage, Compose/Caddy/VPS deployment — **done 2026-12-25** |
| [111](Sprint-111.md) | PlayOSUniverse P5 Achievements and Trophies | Tenant-scoped achievements service: signed definitions, idempotent unlocks, monotonic progress/list API, Postgres storage, Compose/Caddy deployment — **done 2026-12-25** |
| [112](Sprint-112.md) | PlayOS SDK Cloud Services Integration (Leaderboards, Achievements, Offline Queue) | Additive `playos_cloud.h` libplayos API, daemon-supplied base URL/trusted shell tickets, local-first saves queue, manifest schema, sample and SDK docs |
| [113](Sprint-113.md) | PlayOS Shell Cloud Services UI (Trophies and Leaderboards) | OpenXMB Trophies and Leaderboards screens, Game Detail summaries/entry points, offline/unlinked states and non-blocking refresh |
| [114](Sprint-114.md) | Developer Companion Screen and Warm-Reboot Network Recovery | Dev-only Developer Companion screen (SSH/devd enable/disable/restart, Restart Wi-Fi) and MT7921e warm-reboot network recovery |
| [115](Sprint-115.md) | Dedicated Bluetooth Settings Area and Scrollable Settings Hub | Move Bluetooth out of Controller & Input into a dedicated Settings tab; turn the 8-card Settings hub into a scrollable grid with a Bluetooth card — **done 2026-12-26** |
| [116](Sprint-116.md) | Lucide Icon Pack and Appearance Icon-Pack Switch | Vendor a pinned Lucide Icons subset for Settings categories and shell icons; add an Appearance Icon pack row switching Lucide/PlayOS per profile — **done 2026-12-26** |
| [117](Sprint-117.md) | API-First Marketplace Publishing Service | Hosted `marketplaced`: publisher-authenticated `.gpk` upload/verify/store, draft/publish/unpublish, store-key-signed catalog, package downloads, `playos publish --store <url> --token` — **done 2026-12-27** |
| [118](Sprint-118.md) | Marketplace Storage Provisioning and Public VPS Deployment | Dedicated Hetzner volume for packages + `store.playos.dev` HTTPS deploy on the existing VPS (compose/Caddy/Postgres/Keycloak, backups, smoke) — **done 2026-12-27** (100 GB `/srv/marketplace` 65532, hardened `marketplaced`, signed catalog publish/download/verify + negatives, restic/restore; operator volume snapshot/offsite/TOTP/SMTP parked) |
| [119](Sprint-119.md) | PlayOS Store Shell Screens, Navigation and Download/Install UX | Real Store screens in `playos-shell` (catalog, detail, sources, downloads), controller+touch navigation, Download & Install / Update / Play / Uninstall UX, persisted global queue integration and Ally validation — **done 2026-12-28** (real catalog/detail/sources/downloads, QUEUED queue, real Library provider, Ally install→Play→Uninstall + reboot queue evidence; touch/OSK-typed/error-state device checks parked) |
| [120](Sprint-120.md) | VPS and Keycloak Security Hardening | Close the 2026-12-27 VPS/Keycloak audit findings: pending reboot + patched pinned images, master/realm admin hardening + MFA + audit events, SSH/firewall/Docker hardening, Caddy security headers, hardened containers, encrypted offsite backups + restore drill, SMTP-gated email verification/reset, read-only `security-audit.sh` gate — **done 2026-12-27** (live VPS audit 0 failures; TOTP enrollment/SMTP/offsite operator-gated) |
| [121](Sprint-121.md) | Store Catalog Icons and Device Icon Cache | Worker-managed bounded HTTPS icon cache for catalog `icon_url`s, additive libplayos icon-path API, real Store list/detail icons with installed-Library/Lucide fallbacks and refresh invalidation, plus `sdk-reference` icon/republish — **done 2026-12-28** (23/26 valid catalog icons cached on Ally; 3 legacy 1×1 placeholders rejected fail-open; distinct icons in list/detail, offline/reboot/fallback + install/uninstall verified) |

| [122](Sprint-122.md) | PlayOS Game Contract Test Kit and CI Automation | `playos check`/report schema, static/build/host/device contract tiers, `playos ci init`, exported-SDK CI smoke — **done 2026-12-28** |
| [123](Sprint-123.md) | Developer Workbench and Remote Iteration Loop | `playos dev` watch/rebuild/redeploy, profile/bench/crash CLI + MCP parity, verified emulator payload discovery — **done 2026-12-28** |
| [124](Sprint-124.md) | Gamepad Haptics, Hotplug and Input Capabilities | Additive libplayos haptics/hotplug/controller-info APIs, device capability gating, raylib/SDL3/sample integration — **done 2026-12-31** (`playos-platform-api` `620b44e` libplayos 0.11.0/minor 11, `playos-init` `244a07e` Landlock `/dev/input` RW, `playos-samples` `32fc341` controller-visualizer 1.0.2, `playos-tools` `7ef179b`, `playos-reference-devices` `c54aa3c`, 18 capabilities; Ally dev image `dev-s124-20261230` `haptics=1` + pulse/stop/info/terminate evidence + human-confirmed rumble 2026-12-31; hotplug/BACKGROUND parked) |
| [125](Sprint-125.md) | Power, Thermal and Display-Aware Game Runtime | Additive quality recommendation helper, throttled power/thermal polling guidance, refresh-aware frame pacing/sample — **done 2026-12-30** (`playos-platform-api` `c47ecc1`, `playos-samples` `8c6fe2b`, `playos-tools` `d6a843f`, `playos-refdistro` package 0.10.0; libplayos 0.10.0/minor 10, sdk-reference 1.0.3; Ally BALANCED/HIGH/LOW profile transitions; emulator 1.0.3 re-run + AC/DC unplug parked) |
| [126](Sprint-126.md) | Publisher Self-Service and Release Channels | Publisher application/approval, CLI auth login/token cache, draft/private beta/prod channels metadata, compatible production catalog — **done 2026-12-30** (`playos-marketplace` `5b7b863`, `playos-cloud` `e4564f0`/`20f0dd5`, `playos-foundation` `b9400ea`, `playos-tools` `57d3a9c`; live `auth.playos.dev/publisher` + `store.playos.dev` channels; local rehearsal + live smoke/drift/audit green; live real-account walkthrough parked) |
| [127](Sprint-127.md) | Cloud Saves and PlayOSUniverse SDK Expansion | Local-first cloud-save API/queue/conflict model, self-hostable save service + daemon ticket path, sample/deploy evidence — **done 2026-12-31** (`playos-platform-api` `0281208` libplayos 0.12.0/minor 12, `playos-cloud` `ef0b6cf` `savesd` `/api/v1/saves/*` + Postgres quotas + Compose/Caddy, `playos-samples` `673a0c8` cloud-demo 1.0.2, `playos-tools` `7e6e825`, `playos-skills` `f659132`; host 12/12, Go/Postgres, local Compose round-trip; live VPS + Ally device run parked) |
| [128](Sprint-128.md) | SDK Versioning, Lockfile and Cross-Platform Hosts | `playos.lock.json`, `playos sdk install/use/update`, compatibility checks, Linux/WSL2 host matrix + native-host assessment — **done 2026-12-28** |
| [129](Sprint-129.md) | Raylib and SDL Starter Expansion | SDL3 desktop profile, C++/Raylib starter, Rust/Zig FFI starters against libplayos + SDL3/Raylib, template matrix — **done 2026-12-28** (`playos-tools` `04f3974`, `playos-samples` `b023712`, `playos-refdistro` `53b2218`, `playos-skills` `e049fc9`; 140/140 SDK tests, 15 template variants, doc checker 508/0; FFI cargo/zig checks parked; no engine kits) |
| [130](Sprint-130.md) | Asset, Audio and Localization Pipeline | `playos asset check` (`playos-asset-check-v1`), stdlib PNG/JPEG/icon/audio/shader/locale validation, caps + locale convention (`assets/locales/<locale>.json`), template/sample fixtures — **done 2027-01-01** (`playos-tools` `1da1fa8`, `playos-samples` `f703fd3`, `playos-skills` `1c07d46`; SDK tests 174/174, checker 622/0, 8/8 templates + all samples pass; optimize/glslang compile + full validate-templates/smoke matrix parked) |
| [131](Sprint-131.md) | Crash Reporting, Diagnostics and Support Bundles | `playos report`/extended `playos crash` bounded redacted deterministic support bundles (`playos-crash-report-v1`), S137/S139 MCP/hint parity, local-only (optional remote upload parked) — **specified 2026-12-28; implementation-ready (reviewed 2027-01-01)** (optional) |
| [132](Sprint-132.md) | Delta and Patch-Based App Updates | Signed `.gpd` delta packages with CDC copy/insert recipes, publisher auto-delta flow, separate signed `deltas.json` index + marketplace delta storage, worker delta-first update with full `.gpk` fallback — **done 2026-12-28** (`playos-tools` `23468e0`, `playos-runtime` `53fc9e1`, `playos-marketplace` `dff3d52`, `playos-cloud` `22a84ee`, `playos-skills` `abe9d4b`; 145/145 SDK tests, Go/C tests green, local Docker/Postgres E2E delta+fallback verified; VPS deploy + ROG Ally image E2E parked) |
| [133](Sprint-133.md) | PlayOS Store Web Portal (Player Storefront) | Static PlayOS-themed player storefront at `store.playos.dev` — signed-out front page, signed catalog browse + app detail/`.gpk` download, PlayOSUniverse sign-in via `auth.playos.dev` (allowlisted `next` + exact-origin CORS), playos.dev session-aware Store link — **done 2026-12-29** (`playos-marketplace` `21488d0`, `playos-cloud` `f5baaff`, `playos-foundation` `2afe9f4`; local rehearsal + live smoke/audit green; live real-account browser walkthrough parked) |
| [134](Sprint-134.md) | Cloud Saves Rollout, Release and Verification (S127 Follow-ups) | Live `savesd` deploy on auth.playos.dev, dev image/release with libplayos 0.12.0, Ally `cloud-demo` validation, `s27-default` cross-account + crash-state recovery tests — **done 2026-12-31** (`playos-platform-api` `5937172`, `playos-cloud` `bb11921`/`f057034`/`e502a34`, `playos-init` `f20d296` Landlock `/run/resolv.conf` DNS fix, `playos-refdistro` pins + `dev-v0.3.57`; live saves round-trip + smoke/audit/restore; Ally offline+reboot persistence and online save round-trip; 12/12 CTest, 18/18 init; `dev-latest` verify completes with the tag CI run) |
| [135](Sprint-135.md) | Desktop-Hosted PlayOS Session | Hosted compositor/shell/overlay/game window via `playos-session`, overridable runtime/data roots, SDK `session` profile, `playos session` launcher — **done 2026-12-31** (`playos-compositor` `09e883f`, `playos-runtime` `9fa5641`, `playos-platform-api` `7841412`, `playos-shell` `29ddaa7`, `playos-init` `9c5fdcd`, `playos-refdistro` `36ee3ad`, `playos-tools` `b3dd211`, `playos-skills` `9c3c011`, `playos-samples` `770e3d4`; headless-Weston session + `sdk-reference` launch verified with screenshots; host tests init 19/19, compositor 3/3, shell 31/31, runtime 7/7, platform-api 12/12, SDK 162; checker 594/0; `versions.lock` unchanged; real desktop/WSL2 runs, uinput keyboard help and bundle sanitizer parked) |
| [136](Sprint-136.md) | Cloud Definitions Provisioning and Achievement Contract Alignment | Catalog reconcile (`identity/scripts/sync-cloud-defs.sh`) importing published `leaderboards`/`achievements` definitions into `leaderboardd`/`achievementd`; achievement defaults (`points`→0, `target`→1) + SDK validator/schema required-field alignment; 10 s cloud timeouts; selfhost/VPS/tools docs — **done 2026-12-31** (`playos-cloud` `b41ebf3`/`1c627a2`, `playos-tools` `1c76d1e`, `playos-platform-api` `c151656`; local-stack rehearsal PASS incl. reconcile + leaderboard/achievement round-trip; live VPS reconcile `titles=1 skipped=23 failed=0` with definitions unchanged, smoke OK, audit 0 failures/3 pre-existing warnings; SDK 153/153, checker 555/0) |
| [137](Sprint-137.md) | Agent-Native SDK Surface | `playos context`/`playos explain`/project `AGENTS.md`/`playos mcp` stdio server/session `--screenshot` capture — **done 2027-01-01** (`playos-tools` `244c8db`, `playos-skills` `5e36b1b`; 194 SDK tests, 694 doc checks; real headless-Weston `--launch --screenshot`, Claude Code MCP client health check and a 17-tool MCP agent loop verified; external model-in-loop parked) (agent-native track S130 → S137 → S138 → S139 done 2027-01-01; optional S131 remains, implementation-ready reviewed 2027-01-01) |
| [138](Sprint-138.md) | Game Recipes and Procedural Content Kit | `game-recipe-v1` schema + `recipe.valid` check, `raylib-recipe` template with bundled recipe packs, deterministic stdlib `playos asset generate` (palette/icon/sprite/sfx/music/level) — **done 2027-01-01** (`playos-tools` `7c6746b`, `playos-skills` `b8a5140`, `playos-refdistro` `412fbd8`; 207 SDK tests, 797 doc checks, all templates incl. session validated, 3 packs headless-Weston `--launch --screenshot` verified; SDL3 runtime/controller gamepad parked) |
| [139](Sprint-139.md) | Generated-Game Acceptance Kit | `playos test --acceptance` deterministic `playos-acceptance-v1` steps (validate/check/asset_check/build:session/session_smoke/screenshot/package_verify; optional host_profile parked) with headless Weston + honest parked states — **done 2027-01-01** (`playos-tools` `7c38800`, `playos-skills` `5e9cdd3`; 221 SDK tests, 841 doc checks, real headless-Weston good-fixture acceptance + broken fixtures verified; pixel-baseline/host-profile/device acceptance parked) |
| [140](Sprint-140.md) | MicroSD Card Support (Removable Storage) | Ally GL9755 SD host binding (kernel MMC/SDHCI-PCI/exFAT), `playos-init` read-only card mount at `/run/media/sdcard` + `QueryStatus.removable`/`EjectRemovable`/`RemovableStorageChanged`, Settings → Storage & Saves screen with Safe eject, Landlock read-only game access + `playos_storage_get_removable_path()` (libplayos 0.13.0), QEMU emulated-SDHCI validation — **specified 2027-01-01** (independent of the agent-native track; hardware acceptance needs the Ally) |
| [141](Sprint-141.md) | PlayOS.dev Truth, Get PlayOS and Developer/Publishing Pages | Truth pass (shipped vs planned), Get PlayOS install page, store spotlight, `/developers` and `/publishers` pages, 404 and auth-shim cleanup — **done 2027-01-01** (`playos-foundation`: new pages + `site.js` + `check-site.sh` + `gen-site-data.py` + committed snapshots; `check-public-auth`/`check-site`/self-test/local HTTP pass; browser visual pass parked to S144; see Result) |
| [142](Sprint-142.md) | Store Portal Fluidity and Player Storefront Polish | Canonical `/app/<id>` URLs, URL query state + back/scroll, ETag/localStorage catalog cache + offline banner, detail hand-off, store identity/key fingerprint, session `roles` + account menu, a11y/CSP cleanup — **done 2027-01-01** (`playos-marketplace`, `playos-cloud`: Go/Node tests + 22-check headless-Chromium smoke; see Result) |
| [143](Sprint-143.md) | Shared Web Design System, Motion and Font Pipeline | Canonical `tokens.css` + drift checks, WOFF2 fonts + preloads, `web-motion.md` + pointer-gated motion, Keycloak alignment — **done 2027-01-01** (`playos-foundation`, `playos-marketplace`, `playos-cloud`: token/font/Go/Node checks + 9-check headless-Chromium verification + pixel-identical visual regression; see Result) |
| [144](Sprint-144.md) | Web Trust, Accessibility, Discoverability and CI Quality Gates | Privacy/terms/governance/brand/security pages, robots/sitemap/JSON-LD/social, GoatCounter events, WCAG 2.2 AA baseline, link/HTML/axe/Lighthouse/Playwright gates — **done 2027-01-01** (`playos-foundation` trust pages + metadata + analytics hooks + `tools/web/` + `web-verify.yml`; `playos-marketplace` `web-test/` + portal a11y + `portal.css?v=6`/`portal.js?v=5`; `playos-cloud` `tools/webtest/` + `account.yml` `web-pages` + `style.css?v=5`; foundation 53 passed / portal 25 / BFF 2+2, axe 0 violations, 27 links OK, Lighthouse mobile 0.99/1.00/1.00/1.00 + desktop 1.00/0.98/1.00/1.00; see Result) |
| [145](Sprint-145.md) | Store App Metadata and Rich View API | Unsigned metadata views (`meta.json`, extended `/apps/{id}`, app metadata PUT, migration `0004_app_metadata.sql`); signed `catalog-v1` stays unchanged (strict verifier allowlist) — **done 2027-01-01** (`playos-marketplace`: `0004_app_metadata.sql` + `app_metadata`/audit-kind constraint extension, `Get/Upsert/ListAppMetadata` on Postgres+memory repositories, `GET /meta.json` ETag/304 with numeric version ordering, extended `apps/{id}` metadata + channels/architecture, `PUT /apps/{id}/meta` partial update/validation/audit `app_metadata_update`, OpenAPI + `marketplace.md`; Go tests + Postgres integration PASS, golden `catalog-v1` unchanged; see Result) |
| [146](Sprint-146.md) | Rich App Detail, Shareable Pages and Store Transitions | Server-rendered app meta/JSON-LD/OG image, robots/sitemap, rich detail (screenshots, release notes, version history, install guidance), category chips/updated sort, View Transitions — **done 2027-01-01** (`playos-marketplace`: SSR head injection + `/app.html?id=` 302 + `/app/<id>/og.png` (stdlib 1200×630, ETag/cache/monogram) + `robots.txt`/`sitemap.xml`; rich detail from S145 metadata with lightbox/version history/related/sideload disclosure, catalog-wins precedence; `?category=` chips + `?sort=updated`; View Transitions w/ reduced-motion fallback; `portal.css?v=7`/`portal.js?v=6`; `web-test` `serve.py` + LHCI mobile/desktop budgets + `detail.spec.js`; 31 Playwright tests + Go SSR/OG/sitemap tests, LHCI 1.00 across categories mobile+desktop; see Result) |
| [147](Sprint-147.md) | Publisher Console (Web Dashboard, Upload and Admin) | BFF marketplace proxy with server-side tokens/roles/CSRF/streamed upload, tabbed console (overview, packages, upload, profile, admin applications/audit), additive accountd list paging/search + marketplace audit filters/paging — **done 2027-01-01** (`playos-cloud`: 12-route `/publisher/api/marketplace/*` proxy + streamed upload with size cap, `/publisher/api/` JSON fallback, `PLAYOS_WEB_MARKETPLACE_URL`/`PLAYOS_WEB_MAX_UPLOAD_BYTES` compose/env, `ListFilter` offset/query on accountd, `AuditQuery` kind/actor/offset, Go tests incl. `TestAuditListFiltersAndOffset` + `marketplace_test.go`; `playos-marketplace`: audit filters/paging + OpenAPI; `playos-foundation`: `publisher.js?v=2`/`publish.css?v=2` tabbed console, upload/preflight/error mapping, profile metadata, admin drawers, `publisher.spec.js` 13 tests, foundation suite 66 passed/2 skipped; `marketplace.md` §12 + READMEs; local-stack rehearsal PASS incl. S147 proxy block + Postgres integration PASS; live VPS deploy parked; see Result) |
| [148](Sprint-148.md) | Controller Navigation, Interactive Demo and Media Tour | Gamepad/keyboard nav on landing, tour lightbox + responsive media + silent tour video, interactive OpenXMB `demo.html` — **done 2027-01-01** (`playos-foundation`: `gamepad.js?v=1`/`tour.js?v=1`/`demo.js?v=1`; 12 `<picture>` WebP+PNG slides, pause/counter/captions, full-size lightbox with thumbnails/focus trap, next-slide preload, `content-visibility`; 36 WebP derivatives + `tools/build-media.py` + `derivatives.json`; `tools/capture-tour.sh` + 25 s silent `tour.{webm,mp4}` + poster/captions/transcript/README from the host session; `demo.html` interactive Home/Library/Store preview (`FULL_PAGES`, sitemap 10 URLs, no-JS fallback, links from hero/screenshots); `check_site.py` all-`srcset` validation; `style.css?v=6` + cloud `/activate` pin; `interaction.spec.js` 7 tests + visual baselines 22 + LHCI 4 URLs (all 1.00/1.00/1.00/1.00 except pre-existing install a11y 0.98); Playwright 77 passed/2 skipped; AVIF skipped (no encoder on host); see Result) |
| [149](Sprint-149.md) | Community Store Identity, Offline Store, Merchandising and Publisher Stats | Store presentation fields/theming, admin featured list + `featured.json` shelves, conservative service worker offline, aggregate download counters/stats, console UI — **done 2027-01-02** (`playos-marketplace`: `/store` additive presentation fields + config validation, migration `0005_store_featured.sql` (table + `featured_update` audit kind) + admin featured API + public `featured.json`, migration `0006_package_downloads.sql` + status-captured counters + owner/admin `stats`/`downloads` (public detail unchanged), `web/sw.js` embedded + `GET /sw.js` headers, portal theming + Featured/New shelves + SW registration, `portal.css?v=8`/`portal.js?v=7`; `playos-cloud`: BFF `GET/PUT /publisher/api/marketplace/admin/featured`, `featured_update` audit kind, Caddy `/sw.js` route + config check, rehearsal extended; `playos-foundation`: Packages downloads, admin Featured tab, audit filter, `publisher.js?v=3`/`publish.css?v=3`; verification: marketplace Go + Postgres integration + 38 web-test Playwright + LHCI mobile/desktop, cloud Go + config/security checks + local rehearsal, foundation 78 passed/2 skipped, check-sprints/mdbook; see Result) |
| [150](Sprint-150.md) | Web Localization and Internationalization | Per-locale JSON strings + parity checkers, `?lang=`/`localStorage` loader, `hreflang`, `Intl` formatting, German draft locale across site/store/console/auth/Keycloak — **done 2027-01-02** (`playos-foundation`: `site/i18n/{en,de}.json` 660 keys, `i18n.js?v=1` loader, 12 FULL_PAGES + 3 auth pages + `data-i18n`/`data-i18n-attr`, JS `t()` fallbacks with boot gating, hreflang head + sitemap 11 URLs, `style.css?v=8`, auth/site/tour/demo/publisher JS pins, `tools/i18n-check.py` + CI, `docs/web-i18n.md`; `playos-marketplace`: `web/i18n/{en,de}.json` 93 keys, `i18n.js`, `embed.go` `i18n`, portal `t()` strings, `portal.css?v=10`/`portal.js?v=10`, SW `playos-store-v10` precaches `/i18n/*`, `web/tools/i18n-check.py` + CI, `i18n.spec.js`, LHCI script budget 98,304 B; `playos-cloud`: `internal/web/i18n.go` `/activate` + error page localization with `?lang=`/cookie/`Accept-Language`, `style.css?v=8` pin, Keycloak `messages_de.properties` + `locale=en,de` + `footerTagline`, `check-keycloak-messages.sh` + `account.yml`/`identity.yml`; verification: 86 foundation + 43 portal Playwright, Go tests, i18n checkers 0/0, LHCI mobile+desktop pass; see Result) |
| [151](Sprint-151.md) | Amazon SES Email Delivery, Verification and Password Reset | Live Amazon SES SMTP for PlayOSUniverse (`verifyEmail`/`resetPasswordAllowed`/`smtpServer`), accountd `POST /api/v1/accounts` `VERIFY_EMAIL` action, existing-user backfill script, local Mailpit verification/reset E2E, login-theme forgot-password check — **specified 2027-01-01; implementation-ready (operator-gated on AWS SES/DNS/SMTP credentials)** |
| [152](Sprint-152.md) | Facebook and Instagram Presence and Content Pipeline | Official Facebook Page + Instagram Professional account, committed content calendar + branded renderer (1080×1350/1080×1080/1080×1920), stdlib Graph API publisher with dry-run/state/container polling, VPS scheduler, optional insights — **specified 2027-01-01; implementation-ready (operator-gated on Meta assets/token)** |
| [153](Sprint-153.md) | Official playos.dev Email Addresses, Mail DNS and Website Contacts | Cloudflare Email Routing aliases (`hello@`, `support@`, `publishers@`, `press@`, `privacy@`, `security@`, `abuse@`, `postmaster@`, `dmarc@`), SES Send-as replies, Cloudflare DNS cutover preserving Pages/VPS/SES records, `check-mail-dns.sh`, website contacts + `/.well-known/security.txt` — **specified 2027-01-01; implementation-ready (operator-gated on Cloudflare/SES credentials + DNS)** |
| [154](Sprint-154.md) | Licensing, Contribution Terms and Third-Party Compliance | Coherent license stack (MIT code; AGPL-3.0-only servers with MIT daemon/worker; CC BY 4.0 docs/spec; reserved brand), per-repo LICENSE/NOTICE + SPDX, DCO/CLA contribution terms, third-party/SDK/image/container/firmware compliance + asset remediation (shell covers/fonts, samples GPL/assets, refdistro firmware, tools ports/SDK, cloud/marketplace deps/theme), publisher license metadata, website licenses/terms/brand — **done 2027-01-02 (defaults applied: PlayOS contributors; legal review/entity/trademark registration parked in S155; see Result)** |
| [155](Sprint-155.md) | Legal Entity, IP and Trademark Ownership, and Monetization Readiness | Cyprus Ltd incorporation, IP assignment/domains/accounts ownership, PlayOS trademark filings, company copyright holder across LICENSE/CLA/licensing, legal register + terms/privacy/brand/governance/licenses pages, Store/payout/VAT/publisher/commercial-license readiness — **specified 2027-01-01; implementation-ready (operator/legal-gated)** |
| [156](Sprint-156.md) | Donations, Sponsorships and Community Funding | Operator-chosen funding route (GitHub Sponsors/company/fiscal host), approved donation & corporate-sponsorship policy, `playos.dev/support.html` + footer link, `.github/FUNDING.yml` across public repos, ledger/transparency templates, no-perks/no-tax-deductibility wording, accounting setup — **specified 2027-01-02; implementation-ready (operator/legal-gated)** |
| [157](Sprint-157.md) | Device Compatibility Registry, Porting Kit and Certification Framework | Committed `device-registry-v1` compatibility registry + porting kit (`PORTING.md`, profile/entry templates), `playos device check` deterministic `playos-device-conformance-v1` evidence, generated `playos.dev/devices` page, tiered **Community / PlayOS Verified / PlayOS Certified** program with restricted trademark/badge/logo licensing and OEM agreement framework — **specified 2027-01-02; implementation-ready (operator/legal/brand-gated on tier/mark approval, trademark filing, agreement/legal review)** |
| [158](Sprint-158.md) | Store App Display Metadata: Publisher Names, App-Level Categories and Category Vocabulary | Editable app-level display `publisher` + `categories` in `app_metadata` (migration `0007`), publisher override/fallback and category union in `meta.json`/`apps/{id}`, canonical category vocabulary with human labels in console/portal, portal chips/Publisher filter — **done 2027-01-02** (`playos-marketplace`: `0007_app_metadata_display.sql`, `AppMetadata` publisher/categories + Postgres/memory diff-audit, `PUT /apps/{id}/meta` validation, `meta.json`/`apps/{id}` override + union, OpenAPI, `portal.js` `CANONICAL_CATEGORIES`/`categoryLabel` + `category.<slug>` i18n keys, `portal.js?v=11`/SW `playos-store-v11`; `playos-foundation`: Profile tab publisher display name + canonical category picker + extra slugs + validation + override/fallback prefill, `publisher.js?v=6`/`publish.css?v=4`, i18n keys, tests; `playos-cloud`: BFF meta payload + `test-public-local.sh` S158 rehearsal assertions; verification: Go + Postgres integration, 43 portal + 87 foundation Playwright, i18n checkers 0/0, LHCI mobile+desktop, local public-stack rehearsal PASS; see Result) |
| [159](Sprint-159.md) | Boot, Update and Rollback Integrity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 1, V1; Ally flash evidence gated)** |
| [160](Sprint-160.md) | Installer and Recovery UX Maturity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 1, V2)** |
| [161](Sprint-161.md) | Device QA, CI and Validation Automation | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 1, V3)** |
| [162](Sprint-162.md) | Diagnostics, Logging and Support Maturity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 1, V4; **prerequisite S131**)** |
| [163](Sprint-163.md) | Security and Release Operations Maturity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 2, V5; mixed operator/legal gated)** |
| [164](Sprint-164.md) | Storage and Data Lifecycle | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 2, V6; Ally SD evidence gated)** |
| [165](Sprint-165.md) | Power, Thermal, Display and Audio Maturity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 3, V7; hardware evidence gated)** |
| [166](Sprint-166.md) | Device Localization and Accessibility Polish | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 3, V8)** |
| [167](Sprint-167.md) | Store and Library Experience Maturity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 3, V9)** |
| [168](Sprint-168.md) | Networking and Bluetooth Maturity | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 3, V10; device evidence gated)** |
| [169](Sprint-169.md) | Dedicated Audio Service (optional) | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 4, V11; optional/feature bet, ADR-first)** |
| [170](Sprint-170.md) | Input Service (remapping, rear buttons, gyro, multi-controller) (optional) | — ****specified 2027-01-02; implementation-ready** (Lane V Phase 4, V12; optional/feature bet, ADR-first)** |
| [171](Sprint-171.md) | Memory-Map Housekeeping and Documentation Health | Split/trim oversized memory-map docs (`STATUS.md`, `08-gotchas.md`, `MODULES/sdk.md`), add `CONTRIBUTING.md` freshness header, fix MkDocs warnings, refresh pins/status/next-up/costs, and add docs-health CI (`check-map.sh`, `token-audit.sh`, `serve-map.sh build`) — **specified 2027-01-02; implementation-ready (Lane W; docs-only, run immediately/in parallel)** |
| [172](Sprint-172.md) | Multi-Platform Social Footprint, Cross-Posting Pipeline and Community Channels | Official-accounts registry + `playos.dev/channels.html`, owned News page + Atom feed, multi-platform extension of the S152 pipeline (Bluesky custom-domain handle, Mastodon, X pay-per-use budget guard, Threads, YouTube, TikTok audit gate, Discord webhook), clip/thumbnail renderer, Discord/GitHub Discussions/Reddit community runbook, pillars + seeded launch calendar — **specified 2027-01-02; implementation-ready (Lane S; operator-gated on account claiming/credentials/audits and first approval; extends S152)** |
| [173](Sprint-173.md) | Community Device Porting Programme and Contributor Pipeline | Roadmap-derived `device-requests.json` wishlist + validator/drift check, `playos.dev/porting` page with generated wishlist/credits, GitHub issue templates + adopt-a-device issues + Discussions category, contributor quickstart (live-boot test, offline `playos device check`, DCO profile/quirks PR), recognition, device-loan/micro-grant policy, community outreach kit — **specified 2027-01-02; implementation-ready (Lane U; operator-gated on S156 fund/S155 loan wording/GitHub-Discord settings; builds on S157 + S172)** |
| [174](Sprint-174.md) | Sandboxed glibc Guest Runtime (runtime package, compat root, SDK profile) | Signed distribution glibc runtime (`gpk` type `runtime` in `/data/runtimes/`), per-app compat root in a mount namespace built by `playos-init`, SDK `device-glibc` profile, `PT_INTERP` libc validation in `playos validate/publish`, Store runtime provisioning + shell badge, PlayOS compositor/overlay/OSK/reserved-buttons/lifecycle/sandbox preserved — system stays musl-only (ADR-0028) — **specified 2027-01-02; implementation-ready (Lane X; operator-gated on ADR/signing scope; touches init/refdistro/platform-api/tools/marketplace/shell/samples)** |
| [175](Sprint-175.md) | Marketplace Storefront Maturity: Live Metadata Rollout, App-Kind Taxonomy and Extended Metadata | Live S149/S150/S158/S175 deploy + 24-app metadata backfill runbook/tool, app-kind taxonomy decision (kinds stay categories; v1 `type` `game` + S174 `runtime`; `theme` reserved/rejected; no `catalog-v1` change), bounded display-only `tags`/`age_rating`/`requirements`, portal/publisher-console updates — **specified 2027-01-02; implementation-ready** (live rollout operator-gated) |
| [23.1](Sprint-23.1.md)–[23.4](Sprint-23.4.md) | Internet Update Delivery (split) | v3 bundle + key → release manifest → HTTPS fetch/staging → shell flow and E2E |

---

## Implementation Order (dependency-based)

The numeric table above is the historical sprint sequence. **Remaining work
executes in the order below** — within each lane, earlier items gate later
ones, and the diagram at the end is authoritative.

### Done — foundation, do not re-open

Sprints 0–17 (MVP through touch + OSK), 19 (marketplace assessment) and
22 (LVGL spike) are complete; 18 is superseded by 28–29 and its LVGL shell code
is retired. The shell modernization lane (28–40) and the C0 platform
foundations (47–49) are complete; only small device-verification closes remain
for 13 / 13.6 / 13.7 / 14.5 / 9.5 and the parked checks — see Housekeeping.

### Lane A — Shell modernization (complete)

| Order | Sprint | Status | Gates |
|---|---|---|---|
| A1 | [28](Sprint-28.md) — Media Bar core + Games | **done** (2026-12-04; Ally frame timings parked) | S29, and the shell base used by S24/S25/S26 |
| A2 | [29](Sprint-29.md) — Media Bar completion | **done** (2026-12-04; input matrix parked) | the complete shell surface; S24 Store styling |
| A3 | [32](Sprint-32.md) — Interaction & feedback | **done** (2026-12-05; tone/motion feel parked) | A2; independent of S31 |
| A4 | [33](Sprint-33.md) — Information surfaces | **done** (2026-12-05; real playtime session parked) | A2 + A3 (toast); data consumed by A6 |
| A5 | [34](Sprint-34.md) — Robust flows | **done** (2026-12-05; no-radio + destructive hold parked) | A2 + A3 (toast) |
| A6 | [35](Sprint-35.md) — Library organization | **done** (2026-12-05; OSK typing/touch parked) | A4 (playtime data) |
| A7 | [36](Sprint-36.md) — Theme, typography & accents | **done** (2026-12-05; perceptual checks parked) | A2; must land before S24 |
| A8 | [37](Sprint-37.md) — Settings store | **done** (2026-12-05; device migration parked) | A3–A7 settings exist |
| A9 | [38](Sprint-38.md) — Screenshot gallery | **done** (2026-12-05; device checks parked) | A3 (toast); A4 (System rows) |
| A10 | [40](Sprint-40.md) — HDMI hotplug + output policy | **done** (2026-12-05; user-verified on device) | A2 (Media Bar); A8 (settings store); compositor output model |

### Lane B — Identity & accounts (the critical path)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| B1 | [27](Sprint-27.md) — Identity Backbone (Keycloak) | **done** (2026-12-24; host + LAN HTTPS rehearsal) | — |
| B2 | [25](Sprint-25.md) — PlayOSUniverse P1 (device linking) | **done** (2026-12-24; host + real-stack E2E + Ally LAN device E2E on `0.3.24`; OSK/Landlock/offline residuals parked) | **B1** (done) + S21 + S23 |
| B3 | [26](Sprint-26.md) — Website rewrite + SignUp/SignIn | **done** (frontend 2026-09-27; verified 2026-12-24; backend wiring + `/activate` BFF verified on LAN 2026-12-24; live social smoke pending) | B1 (done) / S25 (done) |
| B4 | [101](Sprint-101.md) — PlayOSUniverse On-Device Registration and Dedicated Account Screen | **done** (2026-12-25; accountd create + daemon/libplayos + OpenXMB wizard) | B2 (done) + B1 (done); extends S25 with account creation + OpenXMB Account redesign |
| B5 | [103](Sprint-103.md) — Public PlayOSUniverse Identity Exposure and Web Registration | **done** (2026-12-25; live VPS auth.playos.dev, public registration + Ally device-code link verified, theme + admin rotation) | B3 (done) + B1/B2 (done) + S101/S102 (done) |
| B6 | [120](Sprint-120.md) — VPS and Keycloak Security Hardening | **done** (2026-12-27, executed before S118; live VPS audit 0 failures/4 operator warnings; Keycloak 26.8.4/Caddy 2.11.9/Postgres 16.16, SSH/headers/containers/restic/automation client/TOTP action, SMTP Mailpit E2E) | closes the 2026-12-27 VPS/Keycloak audit; depends B5 + S109–S111 + S117 (S118 rebases on it); gates future public cloud deployments |

### Lane C — Content & delivery (parallel to Lane B)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| C1 | [21](Sprint-21.md) — Local User Profiles | **done** (2026-12-15; QEMU 38/38, Ally 49/49) | — (foundation for S25's `linked_account_id`) |
| C2a | [23.1](Sprint-23.1.md) — Bundle v3 and the update key | **done** | C0 (clock not needed yet — no network) |
| C2b | [23.2](Sprint-23.2.md) — Release artifacts and the signed manifest | **done** (CI dry run green) | C2a |
| C2c | [23.3](Sprint-23.3.md) — Fetch, preflight and staging | **T1–T9 done** (T8 host harness + rootfs assertion 19/19; T9 close-out) | C2a, C2b, C0 (clock) |
| C2d | [23.4](Sprint-23.4.md) — Shell flow and end-to-end | **done** (2026-12-15: T1–T6; QEMU shell-driven 26/26; Ally apply/tamper/rollback) | C2c |
| C2 | [23](Sprint-23.md) — umbrella: decisions, contract, definition of done | **done** (2026-12-15) | C2a–C2d |
| C3 | [117](Sprint-117.md) — API-First Marketplace Publishing Service | **done** (2026-12-27; service/API/CLI/CI + local Docker/Postgres smoke) | S93 + S27/S103 + S109; gates C4 (S118) + S24-T9/T10 + S119-T8 |
| C4 | [118](Sprint-118.md) — Marketplace Storage Provisioning and Public VPS Deployment | **done** (2026-12-27; `store.playos.dev` live with 100 GB volume, hardened `marketplaced`, signed catalog, publish/download/verify + negatives, restic+restore, audit 0 failures/4 operator warnings) | C3 + S103 + S120 (done); unblocks C5 (S24 T9/T10) + C6 (S119 T8) |
| C5 | [24](Sprint-24.md) — Marketplace v1 P2: Device Store Client | **done** (2026-12-27; verify lib/worker/API 0.8.0/init seed/images + official + LAN Ally E2E; published `com.playos.s24-devtest` 1.0.0/1.1.0/1.2.0) | S93 + S27 roles + S118 (done); shell UI is C6/S119 |
| C6 | [119](Sprint-119.md) — PlayOS Store Shell Screens, Navigation and Download/Install UX | **done 2026-12-28** (T1–T10; four Store screens, QUEUED queue, real Library provider, Ally 0.3.43 E2E; parked touch/OSK-typed/LAN UI error states) | consumes S24 `playos_store.h`; S117/S118 done; next remaining product sprint is S95 |

### Lane C0 — Platform foundations (gates C and B)

Small cross-cutting capabilities that several lanes need at once. They produce no
user-facing feature of their own, so they are easy to defer and expensive to defer.

| Order | Sprint | Status | Gates |
|---|---|---|---|
| C0 | [47](Sprint-47.md) — System Time and a Trustworthy Clock | **done** (2026-12-06; suspend wake parked) | S23, S24, S25 (all need a plausible clock for TLS) |
| C0b | [48](Sprint-48.md) — Wi-Fi Profiles That Survive | **done** (2026-12-06; device-verified) | nothing; removes the password prompt and the unreachable-after-boot loop from every later sprint |
| C0c | [49](Sprint-49.md) — Time Zone Selection with Real DST | **done** (2026-12-06; owner-verified on device) | S47; replaces the fixed display offset |
| C0d | [102](Sprint-102.md) — Shared Durable Store for Global and Per-Profile Persistence | **done** (2026-12-25) | after S101; settings/downloads/profiles/account stores; independent of product lanes |

### Dependency diagram

```text
Lane C0  S47 system time ──┬──▶ S23 internet updates
         S102 shared durable store (shell/init/account persistence; after S101)
                           └──▶ S24 marketplace v1 / S25 account linking (TLS clocks)
Lane A   S28 Media Bar core ─▶ S29 completion ─┐
Lane C   S21 local profiles ─────────┤
         S23 internet updates ───────┼──▶ S25 PlayOSUniverse P1 (device)
Lane B   S27 identity backbone ──────┤          ▲
             │                        └──────────┘
             └──▶ S26 website/LAN BFF ──▶ S101 on-device registration + dedicated Account screen
         S117 marketplace API service ──▶ S118 VPS storage/deploy (store.playos.dev) ──┬──▶ S24-T9/T10 (device store E2E + default store)
         S118 store deploy ──▶ S120 VPS/Keycloak hardening (after S118; ops-only)      │
         S24 P2 device store client (T2/T6/T7 start now; worker/verify/API) ─────────────┼──▶ S119-T8 (shell Store E2E on Ally)
         S119 shell Store UI (T1–T7 parallel with mock backend) ─────────────────────────┘
Lane E   S55 graphics stack (GL4.6/ES3.2/VK1.3) ──┬──▶ S56 WSI contract + raw clients
                                                  ├──▶ S57 renderer-agnostic SDK core
                                                  └──▶ S58 raylib ES3/GL43 variants (with S54)
                                                           │
         S56 + S57 + S58 ──────────────────────────────────┴──▶ S59 tooling/docs/consolidation
Lane F   S60 shell/login visual polish (uses S28–S29, S21, S32–S38, S33, S35, S47/S49)
Lane G   S68 OpenXMB kit ─▶ S69 Home/Library split + models ─▶ S70 nav/state/JSON hygiene ─▶ S71 OpenXMB Network/System/Power + retire Media Bar ─▶ S72 classic token/chrome convergence ─▶ S73 per-scene PERF attribution
Lane H   S75 SDF vector primitives ─▶ S76 SVG raster/texture cache ─▶ S77 NanoVG/nanovgXC evaluation spike (ADR-0021 strategy; ADR-0022 GO/NO-GO; no production dependency by default)
Lane I   S78 Stitch-to-shell playbook + screen contract/wiring checker ─▶ Settings OpenXMB + Store placeholder/verification ─▶ S79 typography scale + readable small type + status HUD icons
Lane J   S81 shell transition framework (fade/snapshot compositor + input lockout) ─▶ S82 transition choreography (directional slides, push/reverse, contextual fades, device motion polish)
Lane K   S83 kernel 7.4 migration ─▶ S84 Buildroot/graphics stack refresh (independent of product lanes; gates future kernel/graphics work)
Lane L   S86 device profile contract ─▶ S87 build export/install ─▶ S88 runtime loader/API ─▶ S89 consumer migration/diagnostics (independent of product lanes; precedes Lane N's capability gates)
Lane N   S96 ASUS WMI/Armoury + power profiles ─▶ S97 suspend/S0i3 + MCU ─▶ S98 battery/TDP/display ─▶ S99 Bluetooth (MT7922) ─▶ S100 DRM panic (independent; shared Ally kernel config; S98/S99 consume S89 API)
Lane M   S90 SDK truth/docs/skills ─▶ S91 unified CLI/scaffolding ─▶ S92 standalone SDK bundle/versioning ─▶ S93 .gpk packaging/store ─▶ S94 device deploy/run/log ─▶ S95 content/API/agent integration (independent of product lanes; S92/S93 can overlap)
Lane D   S62 metrics contract ──▶ S63 devd tune/profile/baseline ──┬──▶ S64 benchmark workloads + CI
                  │                                               ├──▶ S65 opt-in profiling image (optional)
                  │                                               └──▶ S66 on-device HUD (optional, after soak)
                  └──────────────────────────────────────────────────▶ (all depend on S62 records)
         S85 agent build/validation/release skill (operational playbook; no product dependency)
Lane O   [Phase 1 — framework: S104 SDL3 runtime ─▶ S105 SDK SDL3 framework + Meson ─▶ S106 PlayOS-SDL bridge + smoke] ─▶ [Phase 2 — port: S107 Taisei build/bundle ─▶ S108 Taisei integration + playbook] (new 2026-12-25; independent of product lanes; Phase 2 adds no image change)
Lane P   S109 cloud service scaffold ─┬─▶ S110 P4 leaderboards ─┐
                                      └─▶ S111 P5 achievements ─┴─▶ S112 SDK cloud API/offline queue ─▶ S113 shell Trophies/Leaderboards UI (new 2026-12-25; after S25/S103; no image change)
Lane Q   S140 microSD card support (Ally GL9755 kernel bind ─▶ init read-only mount/IPC ─▶ shell Storage screen ─▶ Landlock/libplayos path ─▶ Ally + QEMU validation) (new 2027-01-01; independent of the agent-native SDK track)
```

[ADR-0020](adr/ADR-0020-renderer-agnostic-sdk.md) governs Lane E.

### Lane D — Developer velocity (parallel)

Tooling-only; it does not gate the product lanes and must never ship in production.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| D1 | [30](Sprint-30.md) — Dev Companion | **done** (device + QEMU; Ally auto-spawn parked) | — (`ADR-0015`; dev images only) |
| D2 | [31](Sprint-31.md) — Network A/B update | **done** (2026-12-06; dev-only, image rebuild for persistence) | D1 (devd/CLI); S11 A/B engine; dev images only |
| D3 | [39](Sprint-39.md) — Galaga PSP sample port (local-only) | done (local-only, 2026-12-05) | SDK/raylib; **not a release artifact** |
| D4 | [41](Sprint-41.md) — Device control ops | **done** (2026-12-06; destructive rollback parked) | D1/D2; settings.c, control.sock, boot.json |
| D5 | [42](Sprint-42.md) — Deploy/discovery/visual | **done** (2026-12-06) | D4; compositor hot-swap recipe (S40) |
| D6 | [43](Sprint-43.md) — Input injection + harness | **done** (2026-12-06; display/game suites pass) | D4 + D5; one USB kernel image (UINPUT) |
| D7 | [44](Sprint-44.md) — Observability/transport | **done** (2026-12-06; image rebuild for persistence) | D4; S31 upload path |
| D8 | [45](Sprint-45.md) — Device farm/CI | **done** (2026-12-06; runner green; image rebuild for persistence) | D5 (discover) + D6 (harness) |
| D9 | [46](Sprint-46.md) — Kernel/EFI network updates | **done** (2026-12-06; QEMU + ROG Ally) | D2; boot-chain ADR; QEMU first |
| D10 | [50](Sprint-50.md) — Galaga arcade polish (local-only) | **implemented** (2026-12-08; visual/input checks owner-observed) | D3; SDK/raylib; **not a release artifact** |
| D11 | [51](Sprint-51.md) — Galaga cabinet pass (local-only) | **implemented** (2026-12-08; timing/taste owner-observed) | D10; SDK/raylib; **not a release artifact** |
| D12 | [52](Sprint-52.md) — Endless Assault mode (local-only) | **implemented** (2026-12-08; feel owner-observed) | D11; SDK/raylib; **not a release artifact** |
| D13 | [53](Sprint-53.md) — METracker PSP tracker sample port (1080p) | **complete** (2026-12-16; automated Ally checks verified; human controller/audio/background checks parked) | SDK/raylib; sample packaging; GPL scope gate |
| D14 | [62](Sprint-62.md) — Performance metrics contract and frame telemetry | **done** (2026-12-18; host + QEMU + Ally) | —; dev-gated by `/etc/playos/devd.enable`; gates D15–D18 |
| D15 | [63](Sprint-63.md) — Dev companion profiling, tune/monitor and baseline compare | **done** (2026-12-18; host + QEMU schema + Ally, baseline recorded) | D14; builds on D7 (S44) + D8 (S45) |
| D16 | [64](Sprint-64.md) — Benchmark workloads and regression CI | **done** (2026-12-23; host + Ally baseline; QEMU schema + CI dispatch parked) | D15; builds on D8 device farm; no new packages |
| D17 | [65](Sprint-65.md) — Opt-in profiling image and deep diagnostics | **specified** (2026-12-18; realigned 2027-01-01) | D15 (patterns/helpers); optional, separate image only; prod lint |
| D18 | [66](Sprint-66.md) — Optional on-device performance HUD | **specified** (2026-12-18, optional) | D14 + D15; schedule after S62–S64 soak; independent of D16/D17 |
| D19 | [67](Sprint-67.md) — Faster CI image builds (caching, ccache, dev-channel split) | **implemented** (2026-12-18; warm validation passed; target pilot gated off) | — (CI/build infrastructure; independent of product lanes) |
| D20 | [85](Sprint-85.md) — Agent Build, Validation and Release Skill | **done** (2026-12-23; skill authored + dry-run verified; no publishing/flash) | S84 close-out; documentation/skill only; independent of product lanes |

### Lane E — Graphics & SDK compatibility (parallel)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| E1 | [54](Sprint-54.md) — Raylib GLSL 330 shader compatibility on GLES 3.0 | **done** (2026-12-17; T1–T8; Ally + emulator verified) | S5.5 raylib backend; S15 SDK; ADR-0006 |
| E2 | [55](Sprint-55.md) — Graphics stack enablement (OpenGL 4.6, GLES 3.2, Vulkan 1.3) | **done** (2026-12-17; T1–T6; Ally root+sandboxed verified) | — (ADR-0020; independent of E1) |
| E3 | [56](Sprint-56.md) — Game window/WSI contract + raw GL/Vulkan clients | **done** (2026-12-17; contract + samples + Ally sandbox verification) | **E2** (complete) |
| E4 | [57](Sprint-57.md) — Renderer-agnostic SDK core (raylib optional) | **done** (2026-12-17) | **E2**; consumes E3 samples as proof |
| E5 | [58](Sprint-58.md) — Raylib variants: GLES 3.0 + desktop GL 4.3 | **done** (2026-12-18) | **E1** (ES3 translation), **E2** (desktop GL), **E4** (framework layout) |
| E6 | [59](Sprint-59.md) — Graphics SDK tooling, templates and consolidation | **done** (2026-12-18) | **E3 + E4 + E5** |

### Lane F — Shell & login visual polish (post-E)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| F1 | [60](Sprint-60.md) — PlayOS Shell and Login Visual/Interaction Polish (XMB-inspired) | **implemented** (2026-12-18; host 10/10, Ally themes/accent/fallback/flows + dev/prod image rebuild verified; human controller/aesthetic, Recovery/Installer no-GL, QEMU smoke, strict p95 parked) | S28–S29 Media Bar, S21 profiles, S32–S38 shell polish, S33 detail, S35 library, S47/S49 clock/time; S59 complete |
| F2 | [61](Sprint-61.md) — Screenshot Albums | **done** (2026-12-18; host 10/10, Ally album create/move/scope/rename/delete verified) | S38 gallery, S60 visual system |

### Lane G — Shell restructuring (post-F, sequential)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| G1 | [68](Sprint-68.md) — OpenXMB UI Kit and Design Tokens | **done** (2026-12-19) | S60/S61 OpenXMB screens, S62/S63 perf; gates G2–G6 |
| G2 | [69](Sprint-69.md) — Home, Game Library and Library Model Split | **done** (2026-12-19) | G1; splits `SCREEN_HOME`/placeholder library behind a provider seam |
| G3 | [70](Sprint-70.md) — Shell Navigation, State and Parsing Hygiene | **done** (2026-12-19) | G1–G2; one switch path, owned screen state, JSON utility, fd fix |
| G4 | [71](Sprint-71.md) — OpenXMB Network, System and Power Panels; Retire Legacy Media Bar | **done** (2026-12-19) | G1–G3; full Network/System/Power parity, delete `g.legacy` path, theme/background helpers |
| G5 | [72](Sprint-72.md) — Classic Screens Token and Chrome Convergence | **done** (2026-12-19) | G4; unify tokens/chrome/background, Recovery/Installer stay GL-safe |
| G6 | [73](Sprint-73.md) — Per-Scene Shell Performance Attribution and Baselines | **done** (2026-12-19) | S62/S63 + G5; additive `scene` PERF field, devd/CLI scene reporting, baseline |
| G7 | [74](Sprint-74.md) — Shell Residual Polish and Warning Cleanup | **done** (2026-12-19) | G3–G6; System modal token convergence, stale comments, shell warning-free build (23 warnings cleared, ctest 16/16, Ally modal smoke) |

Lane G is the shell restructuring lane derived from
`playos-memorymap/MODULES/shell/restructure.md`; it should land before new OpenXMB
Media/Store screens are built on the same kit/models.

### Lane H — Shell vector rendering quality (post-G)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| H1 | [75](Sprint-75.md) — SDF Vector Primitives for Shell UI | **done** (2026-12-19) | G7/S74; analytic SDF shader for rounded rects/capsules, circles/rings/arcs; host `sdf_math` test 17/17, Ally shader+forced fallback and all scenes idle baseline verified |
| H2 | [76](Sprint-76.md) — SVG Asset Rasterization and Texture Cache | **done** (2026-12-19) | H1; vendored PlutoVG(C11)/PlutoSVG, `shell_svg` straight-alpha rasterizer + 18th suite, SVG-first cached icon textures with PNG/procedural fallback; host/Ally verified |
| H3 | [77](Sprint-77.md) — Vector Renderer Evaluation Spike: NanoVG and nanovgXC | **done** (2026-12-19) | H1–H2; host/Ally measurements; ADR-0022 **NO-GO now** (deferred trigger); classic NanoVG fastest/cleanest, XC slower + image-path artifact, naive RLGL bridge corrupts next frame; no production dependency |

Lane H is the shell vector-quality follow-through from the 2026-12-19 rendering review: SDF
primitives handle capsules/rings/lines now, PlutoSVG/PlutoVG rasterizes shipped SVG assets to
cached textures, and the NanoVG/nanovgXC spike decides whether arbitrary runtime vector paths
are justified later.

### Lane I — Stitch design implementation consistency (post-H)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| I1 | [78](Sprint-78.md) — Stitch-to-Shell Implementation Pipeline and OpenXMB Consistency | **done** (2026-12-19) | H3; playbook/contract + recipe, 13-screen wiring checker (19 host tests), Settings OpenXMB migration, Store placeholder from Home, Ally verification/gap register |
| I2 | [79](Sprint-79.md) — Shell Typography Scale, Readable Small Type and Status HUD Icons | **done** (2026-12-19; host + Ally; QEMU 720p smoke parked) | I1; central text-scale resolver + per-user Text Size, small-role floor, enlarged status telemetry icons/text |
| I3 | [80](Sprint-80.md) — Appearance Font Family Selector | **done** (2026-12-20; host + Ally) | I2; font registry, per-profile Font setting, Appearance dropdown, live font reload |

Lane I makes new Stitch screens repeatable: one documented Stitch↔shell mapping, an enforced
screen wiring contract, OpenXMB parity for Settings, a navigable Store placeholder, and
explicit handling of Stitch-only screens (Cloud & Remote, Downloads, Wi-Fi detail, Media,
login variants). Stitch labels were aligned to shell names on 2026-12-19.


### Lane J — Shell motion and screen transitions (after I)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| J1 | [81](Sprint-81.md) — Shell Screen Transition Framework | **reverted** (2026-12-23; UX preference is instant screen cuts) | I3/S80; not shipped |
| J2 | [82](Sprint-82.md) — Screen Transition Choreography and Motion Polish | **reverted** (2026-12-23; UX preference is instant screen cuts) | J1; not shipped |

Lane J turns the instant `shell_switch_screen()` cut into a coherent console-style motion
language while keeping critical scenes and reduced-motion users instant.

### Lane K — Platform kernel maintenance (parallel)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| K1 | [83](Sprint-83.md) — Linux 7.4 Kernel Upgrade | **done** (2026-12-22; QEMU/emulator/Intel/Ally installed-path verified; Ally live-USB boots parked) | — (independent of shell lanes; touches `playos-refdistro` and close-out docs) |
| K2 | [84](Sprint-84.md) — Buildroot and Graphics Stack Refresh | **done** (2026-12-23; QEMU/emulator/Intel/Ally installed-path verified; Ally live-USB boot parked) | **K1/S83**; `playos-refdistro` only (Buildroot pin + defconfigs); gates future graphics work |

Lane K keeps the image kernel and third-party stack current: S83 moved all five targets from
6.12.103 to 7.4 with matching UAPI headers, enforced tarball hash, migrated board configs and
QEMU/emulator/Ally/A-B validation; S84 bumped the pinned Buildroot to the 2026-12 master
snapshot (`b13b064`) for Mesa 26.3.2, linux-firmware 20261124 and refreshed platform packages,
validated on the same 7.4 kernel.

### Lane L — Device profile contract and runtime wiring (independent, parallel-safe)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| L1 | [86](Sprint-86.md) — Device Profile Contract and Schema | **done** (2026-12-25; spec + schema + validator + CI; profiles normalized) | — |
| L2 | [87](Sprint-87.md) — Build-Time Profile Export and Image Selection | **done** (2026-12-25; exporter + Buildroot package + per-target selection + image/CI assertions) | **L1**; touches `playos-refdistro`, `playos-reference-devices` pin |
| L3 | [88](Sprint-88.md) — Runtime Device Profile Loader and Public Device API | **done** (2026-12-25; loader/API + init status + QEMU/Ally validation) | **L2**; touches `playos-platform-api`, `playos-init` |
| L4 | [89](Sprint-89.md) — Consumer Migration, Hardware Quirks and Profile Diagnostics | **done** (2026-12-25; compositor/shell/overlay/devd/CLI migration + QEMU/Ally evidence; physical button/volume checks parked) | **L3**; closes Lane L |

Lane L turns `playos-reference-devices` metadata into a real PlayOS contract: spec/schema,
build-time export and per-target image selection, a cached `libplayos` loader/API with
profile+probe capability intersection, then consumer migration and read-only diagnostics.
It is independent of the identity/content lanes and can run in parallel; the three profiles
are metadata until S89 closes the consumer migration.

### Lane M — SDK developer experience (independent, parallel-safe)

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| M1 | [90](Sprint-90.md) — SDK Truth, Documentation and Agent Surface | **done** (2026-12-26) | —; touches `playos-tools`, `playos-refdistro` skills |
| M2 | [91](Sprint-91.md) — Unified `playos` CLI and Project Scaffolding | **done** (2026-12-26) | **M1**; touches `playos-tools` SDK CLI/templates |
| M3 | [92](Sprint-92.md) — Reproducible Standalone SDK Distribution and Versioning | **done** (2026-12-26) | **M2**; may overlap M4; touches `playos-refdistro`, `playos-tools` |
| M4 | [93](Sprint-93.md) — Deterministic `.gpk` Packaging, Signing and Store Tooling | **done** (2026-12-26) | **M2**; may overlap M3; canonical P1 for S24 and gates S24 P2 + S94; touches `playos-tools`, spec package/store docs |
| M5 | [94](Sprint-94.md) — SDK Device Deploy, Run and Log Loop | **done** (2026-12-26) | **M4**; touches `playos-tools`, `playos-devd` in `playos-refdistro`, spec protocol doc |
| M6 | [95](Sprint-95.md) — SDK Developer Content, API Cookbook and Agent Integration | **specified** (2026-12-24) | **M2** docs can start early; final after M1–M5; touches SDK docs/templates/samples/skills |

Lane M turns the layered SDK build toolchain into a mature developer product: truthful docs
and agent skills, one `playos` CLI for scaffolding/validation/build/run, a standalone
versioned SDK bundle, deterministic `.gpk` packaging/store tooling, a safe dev device
deploy/run/log loop, and task-based content/API/engine/agent guidance.

### Lane N — ROG Ally hardware enablement (Linux 7.4, independent, parallel-safe)

Kernel 7.4 adds ROG Ally-specific ASUS WMI/Armoury support, AMD PMC suspend and AMDGPU DRM
panic; these sprints enable the hardware wins in PlayOS. N1 is the foundation; N2–N5 all
touch `board/ally/linux.config`, so execute the lane sequentially (or coordinate rebases) and
keep other target configs unchanged.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| N1 | [96](Sprint-96.md) — ROG Ally ASUS WMI/Armoury Enablement and Firmware Power Profiles | **done** (2026-12-25; kernel + platform_profile/EPP mapping + Ally validation) | —; enables the ASUS WMI/Armoury attributes used by N2/N3 and the Ally MCU path for N2 |
| N2 | [97](Sprint-97.md) — ROG Ally Suspend/S0i3 and MCU Wake | **done** (2026-12-26; s2idle + power-button wake validated on Ally) | **N1** (ASUS WMI/MCU); adds PM/SUSPEND/RTC_CLASS/AMD_PMC kernel config + init suspend/log/clock validation |
| N3 | [98](Sprint-98.md) — ROG Ally Battery Care, TDP and Display Controls | **done** (2026-12-26; battery limit + TDP presets + overdrive gating validated on Ally) | **N1** (Armoury/battery sysfs) + **S89** capability API; init IPC/sysfs policy + runtime wrappers + shell Settings rows |
| N4 | [99](Sprint-99.md) — ROG Ally Bluetooth (MT7922) Radio and Controller Support | **done** (2026-12-26; Ally 0.3.43 hci0+BT firmware, private dbus/bluetoothd/playos-bt, 0660 sockets, UI toggle/pairing view; real controller pairing parked) | **N1** (shared Ally kernel config) + **S89** capability API; kernel BT/firmware, private trusted D-Bus + minimal BlueZ/`playos-bt`, shell pairing UI; ADR-0025 |
| N5 | [100](Sprint-100.md) — ROG Ally DRM Panic Diagnostics | **done** (2026-12-26; DRM_PANIC + kmsg + FONTS/TER16x32, dev/prod build, QEMU checks, scratch sysrq panic + auto-reboot on Ally; panel photo parked) | **N1** (shared Ally kernel config); DRM_PANIC/FONT_TER16x32 + scratch panic proof; no runtime change |

Lane N covers only the ROG Ally wins found in the 7.4 kernel review: ASUS WMI/Armoury and
firmware power profiles (S96), S0i3 suspend + Ally MCU wake (S97), battery care/TDP/panel
overdrive (S98), MT7922 Bluetooth (S99) and the DRM panic screen (S100). `CONFIG_SENSORS_ASUS_EC`,
`AMD_HFI`, `AMD_PMF`, `DRM_AMDGPU_USERPTR`/`HSA_AMD` and the nouveau/handheld-EC drivers were
reviewed and are not Ally wins. Bluetooth audio remains deferred (ADR-0007).

### Lane O — SDL3 framework and first third-party SDL port (Phase 1: S104–S106; Phase 2: S107–S108)

Two phases, five sprints. **Phase 1** is framework work only — SDL3 3.4.20 becomes a shared, PlayOS-configured
runtime library in Buildroot/images (S104), the SDK exports it as `frameworks/sdl3` with Meson cross-build
support (S105), and a reusable `playos_sdl` bridge plus sandboxed end-to-end validation proves the framework
(S106). **Phase 2** is the port: Taisei Project is built with the SDK alone and shipped as a `/data/games` bundle
(S107), then fully integrated and verified on the Ally/emulator with a reusable SDL3 porting playbook (S108). No
image/Buildroot/`versions.lock` change is needed in Phase 2. Governed by
[ADR-0024](../adr/ADR-0024-sdl3-framework.md); independent of the product and hardware lanes.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| O1 | [104](Sprint-104.md) — SDL3 Framework Runtime in Buildroot and Target Images | **done** (2026-12-25) | —; Phase 1; touches `playos-refdistro` (br2-external package, five defconfigs, image checks) |
| O2 | [105](Sprint-105.md) — SDK SDL3 Framework Export and Meson Cross-Build Support | **done** (2026-12-25) | **O1**; Phase 1; touches `playos-refdistro` (`export-sdk.sh`), `playos-tools` (SDK framework/Meson/templates/docs) |
| O3 | [106](Sprint-106.md) — PlayOS–SDL3 Bridge and Framework End-to-End Validation | **done** (2026-12-25) | **O1 + O2**; Phase 1; touches `playos-tools` (bridge/template/docs) |
| O4 | [107](Sprint-107.md) — Taisei SDK Build and PlayOS Game Bundle | **done** (2026-12-25) | **O1–O3**; Phase 2; touches `playos-tools` (`ports/taisei`) |
| O5 | [108](Sprint-108.md) — Taisei PlayOS Integration, Verification and SDL Porting Playbook | **done** (2026-12-25) | **O4** (+ O3 bridge); Phase 2; touches `playos-tools`, close-out docs |

### Lane P — PlayOSUniverse cloud services (P4/P5, S109–S113)

The service pattern and contracts are in [Part XV-A — Cloud Services](../cloud-services.md).
**P1 (S109)** delivers the ticket-verifying Go service scaffold, per-service PostgreSQL
database/role pattern, backups and self-host docs. **P2/P3 (S110/S111)** implement the
concrete services (leaderboards, achievements/trophies) on that scaffold, in parallel if
Compose/Caddy merges are coordinated. **P4 (S112)** adds the additive `libplayos`/SDK
integration (offline queue, manifest schema, sample, docs) and **P5 (S113)** adds the
OpenXMB shell Trophies/Leaderboards UI. Independent of the hardware and SDL3/Taisei
lanes; needs S103's public identity stack for live verification. No image/Buildroot
change (SDK export uses existing payload).

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| P1 | [109](Sprint-109.md) — PlayOSUniverse Cloud Service Scaffold and Postgres Service Pattern | **done** (2026-12-25) | S25/S101 + S103; unblocks P2/P3 |
| P2 | [110](Sprint-110.md) — PlayOSUniverse P4 Leaderboards and High Scores | **done** (2026-12-25) | P1; S25 tickets; S103 live stack |
| P3 | [111](Sprint-111.md) — PlayOSUniverse P5 Achievements and Trophies | **done** (2026-12-25) | P1; S25 tickets; S103 live stack |
| P4 | [112](Sprint-112.md) — PlayOS SDK Cloud Services Integration | **done** (2026-12-25) | P2 + P3; S25/S102; unblocks P5 |
| P5 | [113](Sprint-113.md) — PlayOS Shell Cloud Services UI | **done** (2026-12-26) | P2 + P3 + P4; S78/S101 shell OpenXMB patterns |

### Lane Q — Removable storage (microSD, S140)

The ROG Ally microSD slot is a Genesys Logic GL9755 PCIe SD host controller
(`0000:07:00.0`, `17a0:9755`) that the kernel does not bind today: the Ally and QEMU kernel
configs have `# CONFIG_MMC is not set`, while kernel 7.4 already carries the `GLI/9755`
entry in `sdhci-pci`. S140 closes that gap and adds the userspace path — read-only mount at
`/run/media/sdcard`, `control.sock` state and eject, the shell Storage & Saves screen and
sandboxed read-only access. Independent of product and SDK lanes; touches the shared Ally
kernel config and the `playos-shell` Settings hub. The slot hardware is declared in
`playos-spec`/`playos-reference-devices` docs, not as a device-profile capability (state is
dynamic).

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| Q1 | [140](Sprint-140.md) — MicroSD Card Support (Removable Storage) | **specified** (2027-01-01) | S83/S84 kernel 7.4, S97 tick/resume, S98 IPC convention, S119 shell patterns, S124 Landlock optional rule, S135 path roots; hardware acceptance on the Ally |

### Lane R — Public web experience (playos.dev, store.playos.dev, auth/publisher pages; S141–S150, S158) — **complete**

Eleven sprints derived from `playos-foundation/docs/web-experience-propositions.md` mature the public
web surfaces: the Foundation site (`playos.dev`, also served by the BFF), the embedded Store player
portal (`store.playos.dev`), the BFF auth/activate pages and the publisher console
(`auth.playos.dev/publisher`). Phase 1 (S141–S144, done 2027-01-01) is truth, conversion, design-system/motion and
CI gates with no API/spec change; Phase 2 (S145–S148; S145, S146, S147 and S148 done 2027-01-01) adds unsigned store metadata views, rich
shareable app pages, the publisher console and controller/media experiences; Phase 3 (S149–S150)
adds community-store identity/featured/offline/stats and localization; and follow-up R11/S158 adds
app display metadata (editable publisher display name, app-level categories and the canonical
category vocabulary with human labels). Every sprint is web-only:
no OS/kernel/ABI/image change, and the signed `catalog-v1` stays byte-identical
(`playos-runtime/src/verify.c` rejects unknown item keys on existing devices).

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| R1 | [141](Sprint-141.md) — PlayOS.dev Truth, Get PlayOS and Developer/Publishing Pages | **done** (2027-01-01) | — uses shipped S126/S127/S134/S137/S138 facts; touches `playos-foundation` |
| R2 | [142](Sprint-142.md) — Store Portal Fluidity and Player Storefront Polish | **done** (2027-01-01) | S133, S126; touches `playos-marketplace`, `playos-cloud` |
| R3 | [143](Sprint-143.md) — Shared Web Design System, Motion and Font Pipeline | **done** (2027-01-01) | R1/R2 files; touches `playos-foundation`, `playos-marketplace`, `playos-cloud` |
| R4 | [144](Sprint-144.md) — Web Trust, Accessibility, Discoverability and CI Quality Gates | **done** (2027-01-01) | R1/R3 pages; touches all three + CI workflows |
| R5 | [145](Sprint-145.md) — Store App Metadata and Rich View API | **done** (2027-01-01) | S117/S126/S133; touches `playos-marketplace` + spec; **gates R6–R9** |
| R6 | [146](Sprint-146.md) — Rich App Detail, Shareable Pages and Store Transitions | **done** (2027-01-01) | **R2 + R5**; touches `playos-marketplace` |
| R7 | [147](Sprint-147.md) — Publisher Console (Web Dashboard, Upload and Admin) | **done** (2027-01-01) | **R5** + S126; touches `playos-cloud`, `playos-foundation`, `playos-marketplace` (additive) |
| R8 | [148](Sprint-148.md) — Controller Navigation, Interactive Demo and Media Tour | **done** (2027-01-01) | **R1 + R3** (R4 tooling for tests); touches `playos-foundation`, `playos-cloud` (`/activate` `style.css?v=6` pin) |
| R9 | [149](Sprint-149.md) — Community Store Identity, Offline Store, Merchandising and Publisher Stats | **done** (2027-01-01) | **R5 + R6 + R7**; touches `playos-marketplace`, `playos-cloud` (+ store Caddy `/sw.js`), `playos-foundation` |
| R10 | [150](Sprint-150.md) — Web Localization and Internationalization | **done** (2027-01-02; realigned 2027-01-02 after S149/S154 and S158) | **R1–R4, R6–R9** + S154 licenses/license strings + storefront publisher-filter/account-menu follow-up; touches `playos-foundation`, `playos-marketplace`, `playos-cloud` |
| R11 | [158](Sprint-158.md) — Store App Display Metadata: Publisher Names, App-Level Categories and Category Vocabulary | **done** (2027-01-02; after R10/S150) | **R5 + R6 + R7 + R9** + storefront publisher-filter/account-menu follow-up (2027-01-02) and **R10/S150** (shared portal/console strings and pins); touches `playos-marketplace`, `playos-foundation`, `playos-cloud` (rehearsal/tests), `playos-spec`, `playos-memorymap` |

### Lane S — PlayOSUniverse email delivery, official addresses and social presence (S151–S153, S172)

Four operator-gated growth sprints: three specified 2027-01-01 (S151, S152, S153) and S172
(multi-platform social footprint + community channels, specified 2027-01-02, extending S152).
None changes the OS image, kernel, ABI or the signed `catalog-v1`: S151 is identity
infrastructure, S152 is the Facebook/Instagram website tooling/content core, S172 extends that
pipeline to the remaining social/community channels (registry, owned News feed, adapters,
community runbook) and S153 is official mail addresses/DNS plus website contacts. They can run in parallel
with the optional SDK track with one dependency: S153 follows S151 (SES domain/DKIM/MAIL
FROM/DMARC records must exist before the DNS move); S151/S153 touch `playos-cloud`; S152/S153/S172
add paths in `playos-foundation`; **S172 depends on S152-T2..T5** (same pipeline files). **Lane R and S150 are complete (2027-01-02), so shared
site/checker/i18n files are free** — S152/S153/S172 must add `en`/`de` keys to the S150 locale
files and pass both `i18n-check.py` checkers. Each sprint has human owner steps (AWS SES/DNS;
Meta Business portfolio/Pages/App Review/token; Cloudflare nameservers/routing + Send-as;
account claiming/Bluesky `_atproto` DNS TXT/platform audits) and
local/read-only rehearsals so code can land before credentials exist.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| S1 | [151](Sprint-151.md) — Amazon SES Email Delivery, Verification and Password Reset | **specified** (2027-01-01; implementation-ready; operator-gated on AWS SES/DNS/SMTP credentials) | S103/S120 identity stack + S141/S144 auth pages; touches `playos-cloud`, `playos-spec`, `playos-memorymap` |
| S2 | [152](Sprint-152.md) — Facebook and Instagram Presence and Content Pipeline | **specified** (2027-01-01; implementation-ready; operator-gated on Meta assets/token and first approval) | S141/S143/S144 site assets + S148 media tooling + S150 i18n (all done/available); touches `playos-foundation`, `playos-spec`, `playos-memorymap` |
| S3 | [153](Sprint-153.md) — Official playos.dev Email Addresses, Mail DNS and Website Contacts | **specified** (2027-01-01; implementation-ready; operator-gated on Cloudflare/SES credentials + DNS) | S151 (SES DKIM/MAIL FROM/DMARC + SMTP); S141/S144 site trust/footer pages + S150 i18n (done); parallel-safe with S152; touches `playos-cloud`, `playos-foundation`, `playos-spec`, `playos-memorymap` |
| S4 | [172](Sprint-172.md) — Multi-Platform Social Footprint, Cross-Posting Pipeline and Community Channels | **specified** (2027-01-02; implementation-ready; operator-gated on account claiming/credentials/audits and first approval) | **S152-T2..T5** (pipeline core; same wave), S150 i18n + S148 media + S154 brand (done), S153 contacts (when landed); touches `playos-foundation`, `playos-spec`, `playos-memorymap` |

### Lane T — Licensing, legal entity and third-party compliance (S154–S156)

Three coordinated sprints: **S154 (licensing stack) is done 2027-01-02** — MIT code,
AGPL-3.0-only servers with MIT `daemon/`/`worker/` exceptions, CC BY 4.0 docs/site prose,
reserved brand, LICENSE/NOTICE/SPDX + DCO/CLA, publisher license metadata and the website
licenses page are in all 15 repositories. Two remain: **S155** (legal entity/IP/trademark/
monetization readiness) and **S156** (donations/sponsorships), both operator/legal-gated.
S150 is done, so website legal-page edits are unblocked; S153 contacts feed S155/S156 when it
lands. S155 can start its incorporation/IP/trademark steps immediately.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| T1 | [154](Sprint-154.md) — Licensing, Contribution Terms and Third-Party Compliance | **done 2027-01-02** (all 15 repos licensed/noticed/SPDX-checked; defaults applied; legal/entity/CLA review parked in S155; see Result) | S144/S153 site trust/footer pages (after Lane R/S153 shared-page edits), S151–S153 repos stable; touches all 15 repos + `playos-spec`, `playos-memorymap` |
| T2 | [155](Sprint-155.md) — Legal Entity, IP and Trademark Ownership, and Monetization Readiness | **specified** (2027-01-01; implementation-ready; operator/legal-gated on Cyprus company/IP assignment/trademark/legal review) | S154 (license stack/CLA to hold), S153 (contacts), S149/S150 site legal-page edits; incorporation can start immediately; touches all 15 repos + `playos-foundation` docs/legal/site + `playos-spec`, `playos-memorymap` |
| T3 | [156](Sprint-156.md) — Donations, Sponsorships and Community Funding | **specified** (2027-01-02; implementation-ready; operator/legal-gated on funding route/platform KYC/accountant/legal wording) | S155 (entity/legal register), S153 (contacts), S154 (licensing/brand), S150 site edits; touches `playos-foundation` docs/legal/site + all public repos `.github/FUNDING.yml` + `playos-spec`, `playos-memorymap` |

### Lane U — Device compatibility, porting and certification (S157, S173)

One host-tooling/registry/docs sprint specified 2027-01-02. It makes “PlayOS works on this
device” verifiable without gating community ports: a committed compatibility registry and
porting kit, `playos device check` conformance evidence (`playos-device-conformance-v1`),
a generated `playos.dev/devices` page, and a trademark-backed three-tier program —
**Community-supported** (no mark), **PlayOS Verified** (free, evidence-based) and
**PlayOS Certified** (OEM agreement + logo/certification-mark license). MIT/AGPL code
still permits anyone to port or sell a PlayOS device; the PlayOS name, logo and
Verified/Certified marks are restricted under the S154/S155 brand/trademark policy —
the lever that makes the OEM program meaningful. No OS/runtime/image change (uses existing
device-profile/devd/SSH ops, with hardware checks honestly parked when not probed).
Operator/legal/brand-gated on S157-T1; Lane R is complete, while S153 contacts and the S155
legal entity/trademark policy and S156 funding pages remain — registry, porting kit and
`playos device check` code can start early (honest Community-supported entries), final
Verified/Certified marks and agreement terms follow S155.

**Which devices and in what order:** the 2027 market research, the value-based
prioritisation model (value/sprint) and the value-ordered device waves (W0 ASUS ROG/Xbox
Ally family → W1 Lenovo Legion → W2 mainstream AMD + Intel PC/AMD desktop → W3 Steam Deck →
W4 Intel handhelds → W5 NVIDIA decision/desktop console; W-P boutique AMD community track)
live in [Device Market and Support Roadmap](../device-roadmap.md). S157 is the delivery
vehicle (registry/porting kit/`playos device check`); **S173 is the contributor programme**
that turns device support into a community pipeline instead of a first-party purchase list
(device wishlist + `playos.dev/porting`, issue templates and adopt issues, live-boot
quickstart, recognition, device-loan/micro-grant process).

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| U1 | [157](Sprint-157.md) — Device Compatibility Registry, Porting Kit and Certification Framework | **specified** (2027-01-02; implementation-ready; operator/legal/brand-gated on tier/mark approval, trademark filing, agreement/legal review) | S86–S89 device-profile contract/exporter/loader/quirks, S137/S139 CLI/report/doc patterns, S154–S156 licensing/brand/legal/funding; touches `playos-spec` (contract+schemas), `playos-reference-devices` (registry/porting/validator), `playos-tools` (`playos device check`), `playos-foundation` (devices page/brand/legal docs), `playos-memorymap` |
| U2 | [173](Sprint-173.md) — Community Device Porting Programme and Contributor Pipeline | **specified** (2027-01-02; implementation-ready; operator-gated on S156 fund/S155 loan wording/GitHub-Discord settings) | **S157-T3/T4/T6** (registry, `PORTING.md`, `playos device check`, devices page), S172 (Discord/Discussions/social), S156 (device fund), S155 (loan agreement review); touches `playos-reference-devices`, `playos-foundation`, `playos-spec`, `playos-memorymap` |

*Device targets and wave order: [Device Market and Support Roadmap](../device-roadmap.md) (2027-01-02 research + value-based prioritisation; W0–W5, W-P, hardware lab list, OEM targets).*

*Community porting programme: [Sprint 173](Sprint-173.md) — wishlist, `/porting` page, adopt-a-device issues, live-boot quickstart, recognition, loans/micro-grants.*

### Lane V — PlayOS OS maturity and polish (S159–S170, specified 2027-01-02)

Twelve implementation-ready polish/maturity sprints derived from the OS maturity review
(`playos-memorymap/playos-maturity.md` / `playos-roadmap.md`). They close the reliability,
verification, support, data-lifecycle, security-ops and device-experience gaps left after the
web/cloud/Store/SDK sprints, without changing the frozen SDK ABI except through additive,
ADR-backed APIs. Every sprint is web/image-neutral where possible; hardware/operator evidence
(Ally flash/hardware checks, production keys, platform support) is recorded honestly or parked.
Four phases:

| Order | Sprint | Phase | Status | Depends on |
|---|---|---|---|---|
| V1 | [159](Sprint-159.md) — Boot, Update and Rollback Integrity | 1 · Reliability & verification | **specified 2027-01-02; implementation-ready** | S11/S23 A/B, S46 boot manager, S83/S84 stack, S14 installer |
| V2 | [160](Sprint-160.md) — Installer and Recovery UX Maturity | 1 · Reliability & verification | **specified 2027-01-02; implementation-ready** | S159 payload rules, S14/S14.5, S34; S161 for input automation |
| V3 | [161](Sprint-161.md) — Device QA, CI and Validation Automation | 1 · Reliability & verification | **specified 2027-01-02; implementation-ready** | S131/S135/S137/S139 tooling, devd input, existing QEMU scripts/workflows |
| V4 | [162](Sprint-162.md) — Diagnostics, Logging and Support Maturity | 1 · Reliability & verification | **specified 2027-01-02; implementation-ready**; **prerequisite S131** | S131 (must land first or as S162-T1), S100 panic, S123/S135/S137/S139, testing P5–P7 |
| V5 | [163](Sprint-163.md) — Security and Release Operations Maturity | 2 · Security, data & storage | **specified 2027-01-02; implementation-ready**; mixed operator/legal gate | S154 (done), S120 hardening, S162 diagnostics/audit, cloud ops scripts |
| V6 | [164](Sprint-164.md) — Storage and Data Lifecycle | 2 · Security, data & storage | **specified 2027-01-02; implementation-ready** | S140 removable storage, S127/S134 cloud saves, S38 gallery, S119/S121 worker; Ally SD evidence gated |
| V7 | [165](Sprint-165.md) — Power, Thermal, Display and Audio Maturity | 3 · Device experience polish | **specified 2027-01-02; implementation-ready** | S97/S98/S125/S96/S9.5/S124, S161 harness; hardware evidence gated |
| V8 | [166](Sprint-166.md) — Device Localization and Accessibility Polish | 3 · Device experience polish | **specified 2027-01-02; implementation-ready** | S150/S130 locale conventions, S60/S115/S116/S124, S160/S164/S165 strings |
| V9 | [167](Sprint-167.md) — Store and Library Experience Maturity | 3 · Device experience polish | **specified 2027-01-02; implementation-ready** | S119/S121/S149/S158, S132 deltas, S35/S38, S161 input harness, S164 cleanup |
| V10 | [168](Sprint-168.md) — Networking and Bluetooth Maturity | 3 · Device experience polish | **specified 2027-01-02; implementation-ready**; device evidence gated | S16/S114 Wi-Fi, S99/S115 Bluetooth, S159 reconnect, S161 harness |
| V11 | [169](Sprint-169.md) — Dedicated Audio Service *(optional)* | 4 · Optional feature bets | **specified 2027-01-02; implementation-ready** (ADR-first) | S165 audio decision, S8 audio, S99 Bluetooth |
| V12 | [170](Sprint-170.md) — Input Service (remapping, rear buttons, gyro, multi-controller) *(optional)* | 4 · Optional feature bets | **specified 2027-01-02; implementation-ready** (ADR-first) | S166 input/accessibility polish, S13.6/S124/S17/S99, S161 harness |

**Phases:** Phase 1 is the reliability/verification foundation (S159–S162; S162 needs S131 first);
Phase 2 hardens security/release operations and storage/data lifecycle (S163–S164); Phase 3
polishes the device experience (S165–S168); Phase 4 holds optional feature bets (S169–S170).
S159–S168 are the recommended next implementation wave; S169/S170 only if prioritized/funded. **Lane W (S171, docs-only, done 2027-01-02)** restored memory-map health:
`tools/check-map.sh` reports 0 failures/0 warnings, STATUS/gotchas/sdk are split under budget,
MkDocs builds warning-free and docs-health CI (`map-check.yml`) runs on every push/PR.

### Lane W — Memory-map housekeeping and documentation health (S171, done 2027-01-02)

One docs/tooling-only sprint that restores the memory map to a healthy state after rapid
sprint growth: split the over-budget `STATUS.md` (concise dashboard + archive) and
`08-gotchas.md` (index + detail pages), trim/split `MODULES/sdk.md`, give `CONTRIBUTING.md`
its freshness header, fix MkDocs build warnings, refresh pins/costs/next-up/last-verified,
and add a docs-health CI workflow. Delivered 2027-01-02: `STATUS.md` dashboard + 5 archive
parts, `08-gotchas.md` index + 6 `GOTCHAS/` pages, `MODULES/sdk/` 3 pages, `CONTRIBUTING.md`
header, MkDocs warning-free, `check-map.sh` 0 failures/0 warnings, `map-check.yml` CI.
Independent of Lane V and the operator-gated lanes; touched `playos-memorymap` + `playos-spec`.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| W1 | [171](Sprint-171.md) — Memory-Map Housekeeping and Documentation Health | **done** (2027-01-02; docs/tooling-only; `check-map.sh` 0 failures/0 warnings) | S150/S158/Lane V docs present; parallel P3-S* files untouched; touched `playos-memorymap`, `playos-spec` |

### Lane X — Guest glibc compatibility runtime (S174)

One implementation-ready sprint specified 2027-01-02 that lets PlayOS run dynamically
linked **glibc x86_64 games/apps** as sandboxed guests while the system stays **musl-only**:
a signed distribution glibc runtime package (`gpk` type `runtime`, root-owned under
`/data/runtimes/`, built in a separate glibc Buildroot output), a per-app **compat root**
in a private mount namespace built by `playos-init` before the existing Landlock/seccomp/
credential sandbox, an SDK `device-glibc` profile + `PT_INTERP` libc validation in
`playos validate/publish`, Store runtime provisioning + shell badge, and the existing
PlayOS session preserved end to end (compositor xdg-shell/EGL/Vulkan, overlay, OSK,
SYSTEM/QUICK reserved buttons, first-frame rule, background/SUSPEND/TERMINATE, sandbox).
ADR-0028 defines the exception to ADR-0003; glibc is never linked by a PlayOS component
and no glibc enters the rootfs; `catalog-v1` stays unchanged. **Out of scope (V1):**
X11/Xwayland, Qt/GTK runtimes, AppImage/FUSE, Flatpak/Snap, Steam/Proton, 32-bit multilib
(recorded as G6 follow-ups). Operator-gated on S174-T1 (ADR/signing policy/scope); code
tasks can proceed with dev keys. Touches `playos-spec`, `playos-init`, `playos-refdistro`,
`playos-platform-api`, `playos-tools`, `playos-marketplace`, `playos-shell`,
`playos-samples`, `playos-memorymap`; **no compositor/runtime-protocol/cloud change**.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| X1 | [174](Sprint-174.md) — Sandboxed glibc Guest Runtime (runtime package, compat root, SDK profile) | **specified** (2027-01-02; implementation-ready; operator-gated on ADR-0028/signing policy/scope confirmation) | S12 sandbox + S56 game-window contract + S135 desktop-session glibc builds; S24/S119/S121 store/worker, S132 deltas, S145/S158 meta/apps metadata, S154 licensing; touches `playos-spec`, `playos-init`, `playos-refdistro`, `playos-platform-api`, `playos-tools`, `playos-marketplace`, `playos-shell`, `playos-samples`, `playos-memorymap` |

### Lane Y — Emulation and simulation support (roadmap only, 2027-01-02)

A **roadmap, not a sprint yet** — written 2027-01-02 after the owner asked for a
roadmap for emulator/simulator support and adoption, with the integration model
deliberately left open (dedicated emulator UIs vs Shell-launched per-game entries vs a
hybrid; decision D1 after the E0 gate). It covers the legal/content-policy prerequisites
(no ROMs/BIOS/firmware/keys, no Switch/current-gen, allowlist + Store rules, trademark
attribution, GPL/source-offer compliance, S155 counsel review), the technical enablers
(RetroArch/PPSSPP musl-native vs S174 glibc runtime + G6 Qt/GTK runtime, controller/hotkey
layer, ROM library + scoped sandbox allowlist, saves/cloud, dual-screen decision,
performance profiles), target-system waves **E0 policy+spike → E1 retro/PS1/PSP → E2
PS2/GC/Wii/NDS/computers → E3 PS3/Vita (bring-your-own firmware, advanced)**,
distribution/adoption (opt-in Store “Emulation” packages, no image bundling), effort
(E0+E1 ≈ 8–12 sprints after S174; E2 +8–12 incl. Qt runtime; E3 +4–8), risks and the
decisions list D1–D9. **Full document: [Emulation and Simulation Support Roadmap](../emulation-roadmap.md).**
No sprint ID is allocated and no implementation starts before the **G-E0** gate
(policy approved + feasibility spike + D1/D2 decisions).

### Lane Z — Marketplace storefront maturity: live metadata rollout, taxonomy and extended metadata (S175)

One implementation-ready sprint specified 2027-01-02 that closes the follow-up gaps left by
Lane R (S141–S150, S158): land the committed-but-undeployed S149/S150/S158 changes on the
live VPS with a reproducible, idempotent backfill of display publisher names/categories for
the 24 seeded apps (dry-run script + committed mapping + `docs/vps-deploy.md` runbook +
extended smoke/rehearsal), settle the app-kind taxonomy (kinds remain canonical
**categories**; GPK v1 app packages stay `type: "game"`, S174 adds distribution-only
`runtime`, `theme` is documented as reserved/rejected with schema+verifier parity; no
catalog-v1 change; first-class types/catalog-v2 deferred), and add bounded display-only
metadata (`tags` ≤10 slugs, `age_rating` enum, `requirements` controllers/network/
min_storage_mb) across `app_metadata` (migration `0008`), `PUT /apps/{id}/meta`, `meta.json`/
`apps/{id}`, the Store portal (badges, tag search, kind-first chips, single-type filter
hidden) and the publisher console (Kind/Genre pickers, tags/rating/requirements fields).
Coordinates with S174 (start after S174-T2/T6 land). Touches `playos-spec`,
`playos-marketplace`, `playos-foundation`, `playos-cloud`, `playos-tools`,
`playos-runtime` (type-validator parity only), `playos-memorymap`.

| Order | Sprint | Status | Depends on |
|---|---|---|---|
| Z1 | [175](Sprint-175.md) — Marketplace Storefront Maturity: Live Metadata Rollout, App-Kind Taxonomy and Extended Metadata | **specified** (2027-01-02; implementation-ready; live rollout T8 operator-gated) | after S174-T2/T6 (runtime type/metadata); Lane R (S141–S150, S158) complete; no `catalog-v1`/OS change |

### Remaining implementation order (revised 2027-01-02)

Everything shipped through 2027-01-02 is done; the lane tables above remain the dependency
contract. **Lane R is complete** (S141–S150, S158 done 2027-01-02), **Lane W docs health S171 is done
(2027-01-02)**, **S154 licensing is done (2027-01-02)**, **S140 microSD card support is implemented and host/QEMU verified** with the
ROG Ally hardware evidence parked, and only optional **S131** (crash diagnostics, implementation-
ready) remains in the SDK follow-ups alongside optional **S65→S66** (profiling image → HUD);
**S20** (native media/browser) is parked. What remains is the operator/legal-gated growth and
governance work in Lanes S, T and U, plus the **Lane V OS maturity track (S159–S170,
specified 2027-01-02, implementation-ready)**, **Lane X guest glibc runtime (S174,
specified 2027-01-02, implementation-ready)** and **Lane Z marketplace storefront maturity
(S175, specified 2027-01-02, implementation-ready; live rollout operator-gated)**. Recommended next implementation wave is Lane V
Phase 1–3 (S131 → S159 → S160 → S161 → S162 → S163 → S164 → S165 → S166 → S167 → S168 with
S169/S170 optional); the operator/legal-gated Lane S/T/U sprints can run in parallel as
credentials/legal steps arrive.

| Order | Sprint | Track | Status / gate | Depends on / why here |
|---:|---|---|---|---|
| 1 | [131](Sprint-131.md) — Crash Reporting, Diagnostics and Support Bundles *(optional)* | SDK diagnostics | **specified, implementation-ready** (local-only; cloud upload parked) | no operator gate; independent of the lanes below, safe in parallel |
| 2 | [151](Sprint-151.md) — Amazon SES Email Delivery, Verification and Password Reset | Lane S (identity) | **specified, implementation-ready**; operator-gated on AWS SES/DNS/SMTP credentials | first identity item; code tasks (accountd `VERIFY_EMAIL`, Mailpit rehearsal) can land now; unblocks S153 |
| 3 | [153](Sprint-153.md) — Official playos.dev Email Addresses, Mail DNS and Website Contacts | Lane S (identity/website) | **specified, implementation-ready**; operator-gated on Cloudflare/SES credentials + DNS | after S151 (SES DKIM/MAIL FROM/DMARC + SMTP); shared site files free after S150 — add `en`/`de` i18n keys |
| 4 | [152](Sprint-152.md) — Facebook and Instagram Presence and Content Pipeline | Lane S (site/content) | **specified, implementation-ready**; operator-gated on Meta assets/token + first approval | independent code tasks (content calendar, renderer, publisher, scheduler); shared site edits freed by S150; live enablement waits on Meta |
| 5 | [155](Sprint-155.md) — Legal Entity, IP and Trademark Ownership, and Monetization Readiness | Lane T (legal) | **specified, implementation-ready**; operator/legal-gated on Cyprus company, IP assignment, trademark filing, legal review | S154 license stack landed; incorporation can start immediately; gates S156/S157; legal-page edits unblocked after S150 |
| 6 | [156](Sprint-156.md) — Donations, Sponsorships and Community Funding | Lane T (funding) | **specified, implementation-ready**; operator/legal-gated on funding route/platform KYC/accountant/legal wording | after S155 (entity/legal register) + S154 (licensing/brand) + S153 contacts; adds `support.html`, `.github/FUNDING.yml`, policies |
| 7 | [157](Sprint-157.md) — Device Compatibility Registry, Porting Kit and Certification Framework | Lane U (devices) | **specified, implementation-ready**; operator/legal/brand-gated on tier/mark approval, trademark filing, agreement/legal review | after S155 (trademark/entity/legal policy), S154–S156, S153 contacts; registry/porting kit/`playos device check` code can start early, final Verified/Certified marks after S155 |
| 8 | [172](Sprint-172.md) — Multi-Platform Social Footprint, Cross-Posting Pipeline and Community Channels | Lane S (social/community) | **specified, implementation-ready**; operator-gated on account claiming/credentials/audits + first approval | after S152-T2..T5 (pipeline core; then adapters, registry, News feed, community runbook); shared site files free after S150 — add `en`/`de` i18n keys; S153 contacts used in bios/reporting |
| 9 | [174](Sprint-174.md) — Sandboxed glibc Guest Runtime (runtime package, compat root, SDK profile) | Lane X (guest runtime) | **specified, implementation-ready**; operator-gated on ADR-0028/signing policy/scope (T1); code with dev keys | after S12 sandbox/S56 window contract/S135 glibc builds, S24/S119/S121/S132 store, S145/S158 metadata, S154 licensing; system stays musl-only; `catalog-v1` unchanged; Xwayland/Qt/Steam out of scope |
| 10 | Emulation and simulation support — **roadmap only, no sprint yet** (Lane Y) | Lane Y (emulation) | roadmap 2027-01-02; **G-E0** gate (policy + E0 spike + D1/D2 decisions) before any sprint | [Emulation and Simulation Support Roadmap](../emulation-roadmap.md); needs S174 glibc runtime (+ G6 Qt/GTK runtime) for E2/E3, S154/S155 legal, S172/S173 adoption/community |
| 11 | [175](Sprint-175.md) — Marketplace Storefront Maturity: Live Metadata Rollout, App-Kind Taxonomy and Extended Metadata | Lane Z (marketplace storefront) | **specified, implementation-ready**; live rollout S175-T8 operator-gated on VPS access | after S174-T2/T6 (runtime type/metadata), Lane R complete (S149/S150/S158 code undeployed); code tasks can land before live rollout; no `catalog-v1`/OS change |

**Strict single-owner order (from 2027-01-02):** **Lane V:** S131 → S159 → S160 → S161 → S162
→ S163 → S164 → S165 → S166 → S167 → S168 → *(optional S169 → S170)*; **Lane W housekeeping:**
S171 is done (2027-01-02); **Lane X runtime:** S174 (operator-gated on ADR-0028 T1); **Lane Z
storefront:** S175 after S174-T2/T6 (code parallel-safe, T8 live rollout operator-gated); **operator/legal-gated
Lane S/T/U:** S151 → S153 → S152 → S172 → S155 → S156 → S157 (runs in parallel with Lane V where
owners/credentials/legal steps allow).

**Parallel-safe waves (multiple owners/sessions):**

- **Wave A — identity/site code (no blocker for code tasks):** S151 → S153 code, S152 code →
  S172 code, optional S131. Shared `playos-foundation`/`playos-cloud` edits coordinate with the S150
  i18n checkers (`tools/i18n-check.py`, `web/tools/i18n-check.py`); live enablement waits on
  AWS SES/DNS, Cloudflare DNS, Meta approval and account claiming/platform audits.
- **Wave B — legal/entity (operator/legal steps start immediately):** S155 incorporation, IP
  assignment, domain/account ownership and trademark filings can run in parallel with Wave A;
  its website/legal-register tasks wait only for the legal inputs and S154 (done).
- **Wave C — funding:** S156 after S155 lands the entity/legal register and S153 contacts.
- **Wave D — device program:** S157 after S155 trademark/legal policy and S153 contacts; its
  registry/porting kit/`playos device check` code and honest Community-supported entries can
  start earlier, while Verified/Certified marks await the S155/S157-T1 agreement.
- **Wave E — OS maturity (Lane V, implementation-ready):** Phase 1 S159–S162 (S131 first for
  S162) → Phase 2 S163–S164 → Phase 3 S165–S168 → optional Phase 4 S169–S170. Hardware evidence
  gates (Ally flash/SD/BT/thermal, production keys) are recorded honestly or parked.
- **Wave F — documentation health (Lane W, docs-only, done 2027-01-02):** S171 split the
  over-budget memory-map pages, fixed headers/links/MkDocs warnings, refreshed pins and costs,
  and added `map-check.yml` CI running `check-map.sh`, `token-audit.sh` and the MkDocs build.

- **Wave G — marketplace storefront metadata (Lane Z, implementation-ready):** S175 after
  S174-T2/T6 merge; code tasks (migration/API, portal, console, backfill tool, local
  rehearsal) can run in parallel with Lane V; live rollout T8 waits on operator VPS access
  and authorization. Shared `playos-marketplace`/`playos-foundation` files coordinate with
  S174's marketplace edits (do not re-edit concurrently).

**Operator-gated sprints (S151–S153, S155–S157):** all are implementation-ready; code and
local/read-only rehearsals can land before credentials exist, while live enablement waits on
operator steps (AWS SES/DNS, Meta approval, Cloudflare DNS, Cyprus company/bank/trademark,
funding platform KYC). Track progress in `playos-memorymap/STATUS.md` §Next up.

**Parked (not implementation work):** S140 ROG Ally microSD hardware evidence; S9.5 brightness
and other old device checks; S65/S66 optional; S20 parked; manual live browser walkthroughs and
other parked checks live in `playos-memorymap/STATUS.md` §Parked checks. **Done and not in the
queue:** S0–S103 (except parked checks), Lanes L (S86–S89), O (S104–S108), P (S109–S113), Q,
R (S141–S150, S158), S154 and the SDK/marketplace/hardware tracks through S141.
**Reverted 2026-12-23:** S81/S82 (screen transitions) — the shell uses instant screen cuts;
`playos-refdistro` pins remain the release contract.

### Housekeeping / later

- [18](Sprint-18.md) — superseded by [28](Sprint-28.md)–[29](Sprint-29.md); T11/T12 cancelled
- [20](Sprint-20.md) — media & native-browser assessment (refreshed 2026-12-31; assessment only, BF-1…BF-8 foundation defined)
- Device-verification closes: 13, 13.6, 13.7, 14.5, 9.5
- 15 — parked check (desktop profile windowed run)
- Release/CI housekeeping (T9 run, samples' BACKGROUND ack, P5/P6/P7)

---

## Execution Rules

1. Sprints follow dependency order unless an ADR explicitly changes the sequence.
2. A sprint begins only after its required predecessor exit criteria are satisfied.
3. Each sprint must end with a **demonstrable and testable** system outcome.
4. Architecture changes discovered during implementation must be captured in `playos-spec`.
5. Cross-sprint API changes require a version bump and compatibility review.

---

## Post-MVP Roadmap

Add only after the core console lifecycle is stable:

- `playos-device` — hardware and power policy service
- Dropbear SSH — explicit Developer Mode only (minimal wired slice pulled forward in [Sprint 11.6](Sprint-11.6.md); full Wi-Fi remains [Sprint 16](Sprint-16.md))
- Media Bar shell UI — [Sprint 28](Sprint-28.md)–[Sprint 29](Sprint-29.md) replace the withdrawn LVGL plan with a raylib cross-media bar ([ADR-0014](adr/ADR-0014-shell-ui-media-bar.md))
- `playos-update` — PlayOS wrapper around the update engine
- OTA update delivery — on-device internet delivery allocated to [Sprint 23](Sprint-23.md) (GitHub Releases + `playos-init` download); `playos-tools` host helper (download + verify + stage to USB/SD) remains available for sneakernet
- `playos-input` service — remapping, virtual gamepads, gyro, haptics
- Dedicated audio service — mixing, notifications over games
- Bluetooth
- Fast, fully qualified suspend/resume
- Rear-button and special-button support
- Screenshots and screen recording
- Vulkan (RADV) — scheduled by [Sprint 55](Sprint-55.md) (image stack) and Sprints 56–59 (SDK/WSI/tooling)
- VRR and HDR
- External-display profiles
- Download manager and store integration — specified in [Part XI](../marketplace.md) + [Part XII](../store-client.md)
- Cloud saves and user accounts
- Multiple local profiles
- Signed `.gpk` content packages — [Part X](../package-format.md)
- Delta updates
- Telemetry (explicit user consent only)

---

*See [`architecture.md`](architecture.md) for the full system design.*
