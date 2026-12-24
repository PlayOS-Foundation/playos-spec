# Summary

[Introduction](README.md)

---

# Architecture

- [System Architecture](architecture.md)
- [Platform API — libplayos](platform-api.md)
- [Runtime IPC Protocol](runtime-ipc.md)
- [Wayland Protocol](wayland-protocol.md)
- [Game Window Contract](game-window-contract.md)
- [Security Model](security-model.md)
- [Supported Hardware Matrix](hardware-matrix.md)
- [Backend Portability](backend-portability.md)

---

# Content, Marketplace & Online

- [Part X — Package Format (`.gpk`)](package-format.md)
- [Part XI — Cloud and Marketplace](marketplace.md)
- [Part XII — Store Client Surface](store-client.md)
- [Part XIII — Store Tooling & Publishing](store-tooling.md)
- [Part XV — PlayOSUniverse (Online Identity & Cloud Services)](playosuniverse.md)
- [Part XVI — Identity Backbone (OIDC / Keycloak reference)](identity-backbone.md)

---

# Component Specifications

- [playos-init (PID 1)](playos-init-spec.md)
- [playos-compositor](playos-compositor-spec.md)
- [playos-shell](playos-shell-spec.md)
- [playos-overlay](playos-overlay-spec.md)

---

# Build & Development

- [Build Guide](build-guide.md)
- [Kernel Configuration](kernel-config.md)
- [Developer Environment](dev-environment.md)
- [Testing Strategy](testing.md)
- [Performance Baseline](testing/performance-baseline.md)
- [MVP Smoke Test](testing/mvp-smoke-test.md)
- [Installation Guide](installation-guide.md)
- [Partition Layout](partition-layout.md)

---

# Game Developer Guides

- [Building Your First PlayOS Game](docs/building-your-first-game.md)
- [Game Lifecycle](docs/game-lifecycle.md)
- [Game Input](docs/game-input.md)
- [Game Storage](docs/game-storage.md)
- [Game Audio](docs/game-audio.md)
- [Game Performance](docs/game-performance.md)

---

# Delivery

- [Roadmap & MVP Criteria](sprints/roadmap.md)
- [Sprint 0 — Build and UEFI Foundation](sprints/Sprint-0.md)
- [Sprint 1 — `playos-init` and Minimal Boot Supervision](sprints/Sprint-1.md)
- [Sprint 2 — Compositor Skeleton and Wayland Session](sprints/Sprint-2.md)
- [Sprint 2.5 — Cross-Sprint Audit Remediation](sprints/Sprint-2.5.md)
- [Sprint 3 — ROG Ally Kernel and Device Bring-Up](sprints/Sprint-3.md)
- [Sprint 4 — AMDGPU and Native DRM/KMS](sprints/Sprint-4.md)
- [Sprint 5 — Raylib-Powered PlayOS Shell](sprints/Sprint-5.md)
- [Sprint 5.5 — Shell → Raylib 6.0 Migration](sprints/Sprint-5.5.md)
- [Sprint 5.6 — ReposCleanUp](sprints/Sprint-5.6.md)
- [Sprint 6 — Persistent Storage and Game Discovery](sprints/Sprint-6.md)
- [Sprint 7 — Game Launch, Lifecycle, System Button, and Overlay](sprints/Sprint-7.md)
- [Sprint 8 — ALSA Audio](sprints/Sprint-8.md)
- [Sprint 9 — Power, Battery, Thermal, and Suspend Foundations](sprints/Sprint-9.md)
- [Sprint 9.5 — Display Brightness Control](sprints/Sprint-9.5.md)
- [Sprint 10 — Installer and Internal-Disk Deployment](sprints/Sprint-10.md)
- [Sprint 11 — Immutable Images and A/B Updates](sprints/Sprint-11.md)
- [Sprint 11.5 — Pivot-to-Squashfs Boot and A/B Validation](sprints/Sprint-11.5.md)
- [Sprint 11.6 — Developer SSH (Dropbear) + Minimal Wired Network Bring-Up](sprints/Sprint-11.6.md)
- [Sprint 12 — Security Hardening](sprints/Sprint-12.md)
- [Sprint 13 — Intel Expansion](sprints/Sprint-13.md)
- [Sprint 13.6 — Gamepad Identifier Database (SDL mappings)](sprints/Sprint-13.6.md)
- [Sprint 13.7 — Live-USB / Installer Image Consolidation](sprints/Sprint-13.7.md)
- [Sprint 14 — Production Readiness](sprints/Sprint-14.md)
- [Sprint 14.5 — Shell-Owned Install Progress](sprints/Sprint-14.5.md)
- [Sprint 15 — Game Developer SDK](sprints/Sprint-15.md)
- [Sprint 16 — `playos-net` (Wi-Fi)](sprints/Sprint-16.md)
- [Sprint 17 — Touch Input + On-Screen Keyboard (OSK)](sprints/Sprint-17.md)
- [Sprint 18 — LVGL Shell UI (themed)](sprints/Sprint-18.md)
- [Sprint 19 — Marketplace Assessment (Post-MVP)](sprints/Sprint-19.md)
- [Sprint 20 — Native Media & Browser Client Strategy (Post-MVP)](sprints/Sprint-20.md)
- [Sprint 21 — Multiple Local User Profiles (Post-MVP)](sprints/Sprint-21.md)
- [Sprint 22 — LVGL Shell UI Spike (Post-MVP)](sprints/Sprint-22.md)
- [Sprint 23 — Internet Update Delivery (umbrella)](sprints/Sprint-23.md)
  - [Sprint 23.1 — Update Bundle v3 and the Update Key](sprints/Sprint-23.1.md)
  - [Sprint 23.2 — Release Artifacts and the Signed Manifest](sprints/Sprint-23.2.md)
  - [Sprint 23.3 — Fetch, Preflight and Staging](sprints/Sprint-23.3.md)
  - [Sprint 23.4 — Shell Flow and End-to-End](sprints/Sprint-23.4.md)
- [Sprint 24 — Marketplace v1 (P1 + P2)](sprints/Sprint-24.md)
- [Sprint 25 — PlayOSUniverse P1 (accounts, registration, linking)](sprints/Sprint-25.md)
- [Sprint 26 — Public Website Rewrite (product-focused) + SignUp/SignIn](sprints/Sprint-26.md)
- [Sprint 27 — Identity Backbone (OIDC / Keycloak reference)](sprints/Sprint-27.md)
- [Sprint 28 — PlayOS Media Bar Core (Cross-Media-Bar Shell UI)](sprints/Sprint-28.md)
- [Sprint 29 — Media Bar Completion (Settings, Network, System, Recovery, Installer)](sprints/Sprint-29.md)
- [Sprint 30 — Dev Companion (`playos-devd` + `playos-dev`)](sprints/Sprint-30.md)
- [Sprint 31 — Network A/B Update via Dev Companion (dev-only)](sprints/Sprint-31.md)
- [Sprint 32 — Shell Interaction & Feedback Polish](sprints/Sprint-32.md)
- [Sprint 33 — Information Surfaces (Status Bar, About, Game Detail)](sprints/Sprint-33.md)
- [Sprint 34 — Robust Flows and Empty/Error States](sprints/Sprint-34.md)
- [Sprint 35 — Games Library Organization (Groups and Search)](sprints/Sprint-35.md)
- [Sprint 36 — Theme and Per-Category Accent System](sprints/Sprint-36.md)
- [Sprint 37 — Versioned Settings Store](sprints/Sprint-37.md)
- [Sprint 38 — Screenshot Gallery](sprints/Sprint-38.md)
- [Sprint 39 — Galaga PSP Sample Port (local-only)](sprints/Sprint-39.md)
- [Sprint 40 — HDMI Hotplug Safety and Display Output Policy](sprints/Sprint-40.md)
- [Sprint 41 — Dev Companion: Device Control Ops](sprints/Sprint-41.md)
- [Sprint 42 — Dev Companion: Deploy, Discovery and Visual Workflow](sprints/Sprint-42.md)
- [Sprint 43 — Input Injection and Automated Test Harness](sprints/Sprint-43.md)
- [Sprint 44 — Dev Companion: Observability and Transport](sprints/Sprint-44.md)
- [Sprint 45 — Device Farm and CI](sprints/Sprint-45.md)
- [Sprint 46 — Network Kernel/EFI Updates (ADR-gated)](sprints/Sprint-46.md)
- [Sprint 47 — System Time and a Trustworthy Clock](sprints/Sprint-47.md)
- [Sprint 48 — Wi-Fi Profiles That Survive](sprints/Sprint-48.md)
- [Sprint 49 — Time Zone Selection with Real DST](sprints/Sprint-49.md)
- [Sprint 50 — Galaga Arcade Polish (local-only)](sprints/Sprint-50.md)
- [Sprint 51 — Galaga Cabinet Pass (local-only)](sprints/Sprint-51.md)
- [Sprint 52 — Endless Assault Mode (local-only)](sprints/Sprint-52.md)
- [Sprint 53 — METracker PSP Tracker Sample Port (1080p)](sprints/Sprint-53.md)
- [Sprint 54 — Raylib GLSL 330 Shader Compatibility on GLES 3.0](sprints/Sprint-54.md)
- [Sprint 55 — Graphics Stack Enablement (OpenGL 4.6, GLES 3.2, Vulkan 1.3)](sprints/Sprint-55.md)
- [Sprint 56 — PlayOS Game Window Contract and Reference GL/Vulkan Clients](sprints/Sprint-56.md)
- [Sprint 57 — Renderer-Agnostic SDK Core (Platform + Graphics Stacks, Raylib Optional)](sprints/Sprint-57.md)
- [Sprint 58 — Raylib Framework Variants: GLES 3.0 (default) and Desktop OpenGL 4.3](sprints/Sprint-58.md)
- [Sprint 59 — Graphics SDK Tooling, Starter Templates and End-to-End Consolidation](sprints/Sprint-59.md)
- [Sprint 60 — PlayOS Shell and Login Visual/Interaction Polish (XMB-inspired)](sprints/Sprint-60.md)
- [Sprint 61 — Screenshot Albums](sprints/Sprint-61.md)
- [Sprint 62 — Performance Metrics Contract and Frame Telemetry](sprints/Sprint-62.md)
- [Sprint 63 — Dev Companion Profiling, Tune/Monitor and Baseline Compare](sprints/Sprint-63.md)
- [Sprint 64 — Benchmark Workloads and Regression CI](sprints/Sprint-64.md)
- [Sprint 65 — Opt-In Profiling Image and Deep Diagnostics](sprints/Sprint-65.md)
- [Sprint 66 — Optional On-Device Performance HUD](sprints/Sprint-66.md)
- [Sprint 67 — Faster CI Image Builds (Caching, ccache and Dev-Channel Split)](sprints/Sprint-67.md)
- [Sprint 68 — OpenXMB UI Kit and Design Tokens](sprints/Sprint-68.md)
- [Sprint 69 — Home, Game Library and Library Model Split](sprints/Sprint-69.md)
- [Sprint 70 — Shell Navigation, State and Parsing Hygiene](sprints/Sprint-70.md)
- [Sprint 71 — OpenXMB Network, System and Power Panels; Retire Legacy Media Bar](sprints/Sprint-71.md)
- [Sprint 72 — Classic Screens Token and Chrome Convergence](sprints/Sprint-72.md)
- [Sprint 73 — Per-Scene Shell Performance Attribution and Baselines](sprints/Sprint-73.md)
- [Sprint 74 — Shell Residual Polish and Warning Cleanup](sprints/Sprint-74.md)
- [Sprint 75 — SDF Vector Primitives for Shell UI](sprints/Sprint-75.md)
- [Sprint 76 — SVG Asset Rasterization and Texture Cache](sprints/Sprint-76.md)
- [Sprint 77 — Vector Renderer Evaluation Spike: NanoVG and nanovgXC](sprints/Sprint-77.md)
- [Sprint 78 — Stitch-to-Shell Implementation Pipeline and OpenXMB Consistency](sprints/Sprint-78.md)
- [Sprint 79 — Shell Typography Scale, Readable Small Type and Status HUD Icons](sprints/Sprint-79.md)
- [Sprint 80 — Appearance Font Family Selector](sprints/Sprint-80.md)
- [Sprint 81 — Shell Screen Transition Framework](sprints/Sprint-81.md)
- [Sprint 82 — Screen Transition Choreography and Motion Polish](sprints/Sprint-82.md)
- [Sprint 83 — Linux 7.4 Kernel Upgrade](sprints/Sprint-83.md)
- [Sprint 84 — Buildroot and Graphics Stack Refresh](sprints/Sprint-84.md)
- [Sprint 85 — Agent Build, Validation and Release Skill](sprints/Sprint-85.md)
- [Sprint 86 — Device Profile Contract and Schema](sprints/Sprint-86.md)
- [Sprint 87 — Build-Time Profile Export and Image Selection](sprints/Sprint-87.md)
- [Sprint 88 — Runtime Device Profile Loader and Public Device API](sprints/Sprint-88.md)
- [Sprint 89 — Consumer Migration, Hardware Quirks and Profile Diagnostics](sprints/Sprint-89.md)
- [Post-MVP Features](post-mvp.md)
- [Networking Options — Wi-Fi & Bluetooth](sprints/network-options.md)
- [ROG Ally Input Handling](sprints/input-handling.md)

---

# Architecture Decision Records

- [ADR-0001 — Repository Structure](adr/ADR-0001-repository-structure.md)
- [ADR-0002 — IPC Transport](adr/ADR-0002-ipc-transport.md)
- [ADR-0003 — libc Choice (musl)](adr/ADR-0003-libc-choice.md)
- [ADR-0004 — Compositor Framework (wlroots)](adr/ADR-0004-compositor-framework.md)
- [ADR-0005 — Update Engine (RAUC)](adr/ADR-0005-update-engine.md)
- [ADR-0006 — UI Framework (Raylib)](adr/ADR-0006-ui-framework.md)
- [ADR-0007 — Audio Stack (ALSA)](adr/ADR-0007-audio-stack.md)
- [ADR-0008 — GPU Discovery](adr/ADR-0008-gpu-discovery.md)
- [ADR-0009 — Gamepad Identifier Database](adr/ADR-0009-gamepad-mapping-database.md)
- [ADR-0010 — Live USB Is The Installer](adr/ADR-0010-live-usb-installer-consolidation.md)
- [ADR-0011 — Recovery Mode UI](adr/ADR-0011-recovery-ui.md)
- [ADR-0012 — Wi-Fi Stack (wpa_supplicant + dhcpcd, No D-Bus)](adr/ADR-0012-wifi-stack.md)
- [ADR-0013 — Input Delivery Architecture](adr/ADR-0013-input-delivery.md)
- [ADR-0014 — Shell UI: Raylib Media Bar, LVGL Shell Withdrawn](adr/ADR-0014-shell-ui-media-bar.md)
- [ADR-0015 — Dev Companion Channel (Dev Images Only)](adr/ADR-0015-dev-companion.md)
- [ADR-0016 — Boot-Chain A/B with a PlayOS Boot Manager](adr/ADR-0016-boot-chain-ab.md)
- [ADR-0017 — System Time: Kernel RTC, Unauthenticated SNTP, One Status Contract](adr/ADR-0017-system-time.md)
- [ADR-0018 — LVGL Stays for the Overlay On-Screen Keyboard](adr/ADR-0018-lvgl-overlay-osk.md)
- [ADR-0019 — Time Zones by IANA Name, Backed by tzdata](adr/ADR-0019-time-zone-tzdata.md)
- [ADR-0020 — Renderer-Agnostic SDK and Multi-API Graphics Stacks](adr/ADR-0020-renderer-agnostic-sdk.md)
- [ADR-0021 — Shell Vector Rendering: SDF Primitives, Prerasterized SVG Assets, Deferred GPU Vector Layer](adr/ADR-0021-shell-vector-rendering.md)
- [ADR-0022 — Shell Vector Renderer Evaluation: Defer NanoVG and nanovgXC (NO-GO Now)](adr/ADR-0022-shell-vector-renderer-evaluation.md)

---

# Reference

- [Original Design Notes](ideas.md)
- [PlayOS Installer](playos-installer-spec.md)
- [Dev Companion Protocol (v1)](dev-companion-protocol.md)
- [Performance Metrics Contract (v1)](performance-metrics.md)
- [The Desktop Shim (SDK design)](sdk-desktop-shim.md)
- [The Emulator Profile (SDK design)](sdk-emulator-profile.md)
