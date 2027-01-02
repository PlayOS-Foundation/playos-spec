# PlayOS Device Market and Support Roadmap

> **Status:** research/roadmap — 2027-01-02 (market snapshot Jan 2027). Companion to
> [Supported Hardware Matrix](hardware-matrix.md), [Device Profiles](device-profiles.md) and
> [Sprint 157](sprints/Sprint-157.md) (tiered registry + porting kit + certification).
> This document is strategy and prioritisation; the executable work packages are S157 and
> the follow-up sprints named per wave.

## 1. Purpose and scope

PlayOS supports **x86_64 gaming PCs that behave like a console**: handheld gaming PCs,
console-form-factor desktop PCs, and (later) gaming PCs with discrete GPUs. This roadmap
answers three questions:

1. **What devices exist** in the market (January 2027) that PlayOS could support.
2. **How much work** each device family is, given the existing ROG Ally bring-up, the
   device-profile contract (S86–S89) and the Linux kernel 7.4 / Mesa stack PlayOS already
   ships.
3. **In what order** PlayOS should target them, and what hardware/evidence each wave needs.

**Out of scope / not supported:** ARM/Android handhelds (Snapdragon G-series, Dimensity,
Ayaneo Pocket/KONKR, AYN Odin/Thor, Retroid, Razer Edge, Logitech G Cloud), phones,
dedicated consoles (Switch, PS5, Xbox consoles) and VR hardware (Valve Steam Frame).
PlayOS is x86_64 only and boots from its own UEFI payload.

---

## 2. Market snapshot (January 2027)

### 2.1 What the market looks like

- **The handheld PC market fragmented into SoC families, not one architecture.** The
  dominant x86 platforms in 2026/2027 are AMD (Z1 Extreme → Z2 Go/Z2 Extreme → Ryzen AI 9
  HX 370 → Ryzen AI Max+ 395 "Strix Halo"), Intel (Core Ultra 1st/2nd gen → Intel
  **Arc G3 / Arc G3 Extreme** in late 2026) and Valve's Steam Deck APU (AMD "Van Gogh").
- **2026 pushed upmarket.** New flagships: ROG Xbox Ally X20 (Dec 2026, OLED + TMR sticks,
  $1,299), Acer Predator Atlas 8 / Atlas 8 Extreme (Oct 2026, Intel Arc G3, £999–£1,499),
  Lenovo Legion Go 2 (up to $1,999, SteamOS version June 2026), MSI Claw 8 EX AI+
  (Computex 2026), OneXPlayer 3 (Intel Arc G3 Extreme), GPD Win Max 3 (Ryzen AI Max+ 395,
  9.06" 165 Hz), Legion Go Beam (cheaper Lenovo, Nov 2026). Entry prices are rising while
  affordable previous-gen devices (ROG Ally, Legion Go S, Legion Go, MSI Claw A8, Ayaneo
  and GPD 7840U/8840U units) stay in the channel.
- **The OS is the battleground.** Every device ships Windows 11, but Linux handhelds are
  now a real market: SteamOS runs on Steam Deck and is licensed on Legion Go S and
  Legion Go 2 (June 2026); Valve's **Steam Machine** console PC launched June 2026; the
  community distro Bazzite reported **over 100,000 weekly active devices** (Oct 2026) with
  device support often ahead of SteamOS; CachyOS and Debian (a new Debian Gaming Hardware
  Team, Nov 2026) are also targeting handhelds. Linux kernel 7.4 (Dec 2026) — the kernel
  PlayOS already ships — lands more handheld work and AMD HDMI 2.1 by default.
- **Steam Deck 2 is not out.** Valve says it is close (mid-2026), press reports point to
  a 2027/2028 window (Zen 6/RDNA 5 class). It is a watchlist device, not a 2027 target.
- **Console-like UI is proven demand, but every Linux option is Steam-first.** SteamOS,
  Bazzite, CachyOS and ChimeraOS are launchers around the Steam client. PlayOS's position
  — a **console OS with its own controller-first shell, sandboxed games, A/B rollback, a
  built-in Store and PlayOSUniverse** — is a different, complementary proposition: it is
  the only option that treats the device as a console rather than a desktop with a
  launcher. That is the pitch for both players and OEMs.

### 2.2 Strategic reads for PlayOS

1. **Amdahl's law is hardware reuse, not device count.** Kernel/Mesa work is shared per
   SoC family (`amdgpu`/RDNA2–3.5, `xe`/Arc, `i915`); per-device work is vendor EC/WMI,
   audio codec/amp quirks, input mapping, power/TDP tables and suspend — which is exactly
   what the S86–S89 device-profile contract and S157 registry already model.
2. **What PlayOS already did for the ROG Ally transfers to the whole ASUS Xbox Ally
   family** (same vendor EC/WMI, same button semantics, same codec family, same Wi-Fi
   vendor). The 2025–2026 ASUS devices are the largest new cohort and the cheapest win.
3. **SteamOS-licensed devices are the easiest ports** because Valve/Lenovo did the
   hardware enablement upstream (Legion Go S, Legion Go 2). Linux kernel/Mesa support is
   already in 7.4 + Mesa 26.x.
4. **The boutique AMD market (Ayaneo, GPD, OneXPlayer, AOKZOE, Zotac) is large but
   fragmented**: many models, varying EC/audio/Wi-Fi, small support teams. Treat it as a
   **community-tier** programme with a generic AMD image + DMI auto-detection + community
   profiles, not as individual first-party ports.
5. **Intel is the next big platform.** MSI Claw (Meteor Lake/Lunar Lake) and the 2026
   Arc G3 devices (Acer Predator Atlas 8, OneXPlayer 3, MSI Claw 8 EX AI+) need the Intel
   graphics/audio path that PlayOS's Intel PC target (S13) already starts. This is a
   platform bring-up, then per-device profiles.
6. **Discrete-GPU PCs are the second market** (PlayOS's "Intel PCs with AMD and NVIDIA
   GPUs" promise, Steam Machine-class console PCs, mini PCs). NVIDIA remains the largest
   gap: PlayOS currently binds no NVIDIA driver and has no NVIDIA acceleration path.
7. **Certification is the monetisation/brand lever** (S154/S155/S157): users install
   PlayOS on any device for free; an OEM agreement and the Verified/Certified marks are
   what official vendor support buys. Start conversations with the vendors whose hardware
   is closest to certified (ASUS, Lenovo, MSI, Acer, Valve) once S155/S157 are approved.

---

## 3. PlayOS support baseline (what exists today)

| Area | Today | Notes |
|---|---|---|
| Reference device | **ASUS ROG Ally (2023)** — validated since Sprints 0–12 | AMD Z1 Extreme, amdgpu, ALC294+CS35L41, ASUS EC/WMI, 7" 1080p 120 Hz |
| Second target | **ASUS ZenBook UX530** (Intel HD 620 + NVIDIA dGPU unbound) | `playos_intel_pc_defconfig` builds in CI; on-device validation pending (S13) |
| Dev/CI | QEMU x86_64 + OVMF; emulator profile | no hardware dependency |
| Kernel / graphics | **Linux kernel 7.4**, Mesa (radeonsi/iris), wlroots 0.20, Raylib 6.0 | kernel 7.4 landed Dec 2026 upstream with more handheld support |
| Device metadata | `device-profile.toml` v1 (S86), runtime loader/API (S88), consumers/quirks (S89) | capabilities: touch, brightness, battery, battery-limit, TDP, panel-overdrive, BT, haptics, hotplug, gyro(reserved), firmware_profile, suspend_s0i3 |
| Device support status | [Supported Hardware Matrix](hardware-matrix.md) last updated 2026-08-24 (Sprint 13) | needs refresh as waves land |
| Device builds | `playos_ally_defconfig`, `playos_ally_production_defconfig`, `playos_intel_pc_defconfig`, `playos_qemu_x86_64_defconfig`, `playos_emulator_defconfig` | one defconfig per family; device profiles are runtime metadata |
| Registry / tiers / conformance | **Sprint 157 specified** (Community / PlayOS Verified / PlayOS Certified; `playos device check`) | not implemented yet — the vehicle for every wave below |
| Device lab | ROG Ally (primary), ZenBook UX530, ROG Ally at `192.168.0.115` via dev MCP | additional units need buying/borrowing (see §7) |

**Support definition (what "PlayOS supports device X" means):** boots to the shell from
the PlayOS EFI payload; display, brightness, audio, Wi-Fi, Bluetooth, input (controller,
overlay/reserved buttons, touch, haptics where present), battery/TDP/charge-limit, sleep-
wake and game launch/sandbox all work; a `device-profile.toml` exists, validates and is
exported into the image; `playos device check` records conformance evidence; the device is
listed in the S157 registry at its honest tier.

---

## 4. Device inventory (x86_64)

Legend — **SoC** = APU/CPU family; **PlayOS delta** = work beyond a device profile;
**Wave / tier**: W0 = now, W1–W5 as in §5; *C* = community-support target, *V* = PlayOS
Verified target, *Cert* = PlayOS Certified candidate (OEM-gated). Specs are as published
by vendors/press at Jan 2027; confirm at bring-up where marked *TBC*.

### 4.1 ASUS / ROG / Xbox Ally family (AMD; Wave 0 — highest reuse)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **ASUS ROG Ally RC71L (2023)** | Ryzen Z1 Extreme / Z1 · RDNA3 12 CU (Z1: 4) | 16 GB · 7" 1080p 120 Hz IPS · 40 Wh | reference device done (EC/WMI, ALC294+CS35L41, MT7922/AX210, xpad, TDP/battery limit/suspend) | **W0 · V (evidence pending S157-T5)** |
| **ASUS ROG Ally X RC72LA (2024)** | Z1 Extreme · RDNA3 12 CU | 24 GB LPDDR5X-7500 · 7" 1080p 120 Hz · 80 Wh, M.2 2280 | DMI ID + battery/TDP tables/EC differences (same vendor stack); likely a profile-only delta with one kernel quirk pass | **W0 · V** |
| **ASUS ROG Xbox Ally (2025)** | Ryzen Z2 A (Zen2 4c/8t + RDNA2 8 CU) · entry tier | 16 GB LPDDR5 · 7" 1080p 120 Hz · 60 Wh | ASUS EC/WMI reuse; different APU (RDNA2/`amdgpu` already); Z2 A package/PMF table; Xbox button layout aliases; audio codec check | **W0 · V** |
| **ASUS ROG Xbox Ally X (2025)** | Ryzen AI Z2 Extreme (Zen5 + RDNA3.5 16 CU) | 24 GB LPDDR5X · 7" 1080p 120 Hz · 80 Wh | new APU support (kernel 7.4/Mesa ok per ecosystem), PMF/TDP tables, Xbox layout aliases, audio/Wi-Fi check | **W0 · V · Cert candidate** |
| **ASUS ROG Xbox Ally X20 (2026)** | Z2 Extreme class (same performance class as Ally X per reviews; *APU/OLED panel TBC*) | 24 GB+ · **OLED** (larger) · ~same battery · TMR sticks | OLED panel + HDR/VRR path, new DMI/EC, TMR-stick deadzones in profile, firmware | **W0/W1 · V** |
| *ASUS ROG Flow Z13 (2025)* | Ryzen AI Max+ 395 (Strix Halo) tablet | 13" LPDDR5X | not a handheld — treat with desktop/tablet wave (W3+) | W3+ · C |

### 4.2 Lenovo Legion Go family (AMD; Wave 1 — SteamOS-validated hardware)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **Lenovo Legion Go (2023)** | Z1 Extreme / Z1 · RDNA3 12 CU | 16 GB LPDDR5X · 8.8" 2560×1600 144 Hz · 49.2 Wh · detachable controllers + trackpad | Lenovo WMI/EC (TDP, fan, charge limit), detachable-controller input model (side controllers, FPS mode), trackpad, 144 Hz/1600p mode, audio codec | **W1 · V** |
| **Lenovo Legion Go S (2025)** | Z2 Go (SteamOS SKU) / Z1 Extreme (Windows SKU) | 16–32 GB · 8" 1200p 120 Hz · 55.5 Wh | SteamOS-certified hardware → upstream kernel support; Lenovo WMI/TDP, audio, Wi-Fi; Z2 Go APU table | **W1 · V · Cert candidate** |
| **Lenovo Legion Go 2 (2025/2026)** | Ryzen Z2 Extreme · RDNA3.5 16 CU | 32 GB LPDDR5X · 8.8" OLED 144 Hz VRR · 74 Wh | Z2 Extreme reuse from Ally X, Lenovo WMI + OLED/VRR panel, audio, suspend quirks; **SteamOS version Jun 2026** → upstream-friendly | **W1 · V · Cert candidate** |
| **Lenovo Legion Go Beam (2026, announced Nov 2026)** | *TBC* (simpler/cheaper Lenovo handheld) | *TBC* | expect Legion Go S-class internals; add when specs/reviews land | W2 watchlist · C/V |

### 4.3 MSI Claw family (Intel + AMD; Wave 1 AMD / Wave 4 Intel)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **MSI Claw A8 (2025/2026)** | Ryzen Z2 Extreme · RDNA3.5 16 CU | 24 GB · 8" 1200p 120 Hz · 80 Wh | Z2 Extreme reuse; MSI EC/WMI (TDP/fan/charge), audio, Wi-Fi, button aliases | **W1 · V** |
| **MSI Claw 8 AI+ (2025)** | Core Ultra 7 258V (Lunar Lake) · Arc 140V (Xe2, 8 Xe cores) | 32 GB LPDDR5X · 8" 1200p 120 Hz VRR · 80 Wh | Intel platform path: `xe` DRM, Mesa Xe2, Intel SOF audio, Intel Wi-Fi 7, MSI WMI, Thunderbolt 4 | **W4 · V** |
| **MSI Claw 7 AI+ (2025)** | Core Ultra 7 258V | 16/32 GB · 7" 1080p 120 Hz | same as Claw 8 AI+ (profile delta) | **W4 · C/V** |
| **MSI Claw A1M (2024)** | Core Ultra 5 135H / 7 155H (Meteor Lake) · Arc Alchemist 8 Xe | 16 GB LPDDR5-6400 · 7" 1080p 120 Hz · 53 Wh | older Intel path (`i915` vs `xe`), Meteor Lake graphics, SOF audio, Killer BE1750 Wi-Fi 7 | **W4 · C** (low priority) |
| **MSI Claw 8 EX AI+ (2026, Computex)** | *Intel Arc G3 Extreme TBC* / Lunar Lake refresh | 8" · *TBC* | Intel W4 platform + new WMI/EC | **W4 · V** |

### 4.4 Acer handhelds (AMD Wave 1 / Intel Wave 4)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **Acer Nitro Blaze 7 (2024)** | Ryzen 7 8840HS · RDNA3 12 CU | 16 GB · 7" 1080p 144 Hz | 8840U-class (W2 APU) + Acer WMI/EC + audio/Wi-Fi quirks | W2 · C |
| **Acer Nitro Blaze 8 / Blaze 11 (2025)** | Ryzen Z2 Extreme (Blaze 8) / 8840HS-or-Z2E (Blaze 11, *TBC*) | 8.8" 1600p 144 Hz / 10.95" 2560×1600 120 Hz | Acer WMI + big-display scaling (shell uses fractions), audio, input | **W1/W2 · V (8), C (11)** |
| **Acer Predator Atlas 8 / Atlas 8 Extreme (Oct 2026)** | **Intel Arc G3 / Arc G3 Extreme** | 16–32 GB · 8" · 60/80 Wh · TMR sticks · dual-mode triggers | new Intel handheld platform: `xe` (Arc G3), Mesa 26.x, Intel audio/Wi-Fi, Acer WMI, TMR stick profile, dual-mode trigger mapping | **W4 · V** |

### 4.5 Valve (Wave 5 — community-first, distinct OS baseline)

| Device (year) | SoC / GPU | Memory · Display · Battery | PlayOS delta | Wave / tier |
|---|---|---|---|---|
| **Steam Deck LCD (2022)** | "Aerith" Zen2 4c/8t + RDNA2 8 CU | 16 GB LPDDR5 · 7" 1280×800 60 Hz · 40 Wh | amdgpu RDNA2, `hid-steam` controller, panel/backlight, fan/thermal, Wi-Fi; no SteamOS stack | **W5 · C** |
| **Steam Deck OLED (2023)** | "Sephiroth" 6 nm | 16 GB LPDDR5X · 7.4" 1280×800 90 Hz HDR OLED · 50 Wh · Wi-Fi 6E | OLED/HDR + 90 Hz mode, Wi-Fi 6E, `hid-steam` | **W5 · C** |
| **Steam Machine (Valve, Jun 2026)** | AMD Zen 4 6c + RDNA3 dGPU, SteamOS | console desktop form factor | discrete-AMD desktop path (see W3+/§4.7), no handheld battery/TDP/EC | W5 · C/V |
| *Steam Deck 2* (not released; rumoured Zen 6/RDNA 5, 2027–2028) | — | — | watchlist; add when shipping | watchlist |
| *Steam Frame (VR, Dec 2026)* | — | — | out of scope (VR) | out |

### 4.6 Boutique AMD handhelds (Wave 2 — community programme)

Many models, one shared platform (AMD 6800U/7840U/8840U/8840HS → HX 370 → AI Max+ 395),
varying EC/audio/Wi-Fi and mostly unvalidated by PlayOS. The **generic AMD handheld image
+ DMI detection + community device profiles** is the strategy; each device below is a
profile + quirk entry, not a bespoke port. Representative models (not exhaustive — the S157
registry is the canonical list):

| Family / vendor | Representative devices (year) | SoC / GPU | Wave / tier |
|---|---|---|---|
| **Ayaneo** | Ayaneo 2/2S (2022–23, 6800U/7840U), Geek/Geek 1S (2023), Air/Air Plus/Air 1S (2022–23, 5560U–7840U), Slide (2023, 7840U), Flip DS/Flip KB (2024, 7840U dual-screen/clamshell), Kun (2023–24, 7840U/HX 370), Next Lite (2024, 4500U budget), **Ayaneo 3 (2024–25, Ryzen AI 9 HX 370, modular controllers, HDR OLED)**, Next 2 (*TBC*) | RDNA2/RDNA3/RDNA3.5 | W2 · C (Ayaneo 3: V candidate) |
| **GPD** | Win 4 (2023, 6800U/7840U), Win Mini (2023–24, 7840U/8840U clamshell), Win Max 2 (2024, 8840U 10.1"), **Win 5 (2025–26, Ryzen AI Max+ 395)**, **Win Max 3 (Jul 2026, Ryzen AI Max+ 395/388, 9.06" 165 Hz)** | RDNA2/RDNA3/RDNA3.5/Strix Halo | W2 · C (Win 5/Max 3: W3 · C/V) |
| **OneXPlayer / One-Netbook** | OneXPlayer 2/2 Pro (2023, 6800U/7840U 8.4"), X1 (2024, 8840U/155H 10.95"), X1 Mini (2024, 8840U), F1 / F1 Pro (2024–25, 8840U/HX 370 OLED), X1 Pro (2025, HX 370), G1 (2025, mini laptop), **OneXFly Apex (2026, high-power Strix Halo-class)**, **OneXPlayer 3 (Jun–Jul 2026, Intel Arc G3 Extreme, 3-in-1)**, OneXPlayer X2 Mini Pro (2026) | AMD + Intel | W2 · C (HX 370/Strix Halo), **W4 · V (OneXPlayer 3, Intel)** |
| **AOKZOE** | A1/A1 Pro (2022–23, 6800U/7840U), A2 (2024, 8840U), **A1X (2025, HX 370)** | RDNA3/RDNA3.5 | W2 · C |
| **Zotac** | Zone (2024, Ryzen 7 8840U, 7" AMOLED 120 Hz, dual trackpads) | RDNA3 | W2 · C |
| **Tecno** | Pocket Go (2024, 8840U) | RDNA3 | W2 · C |
| **Legacy/budget** | Anbernic Win600 (2022, Athlon/3020e), Ayaneo Next Lite (4500U) | old Vega | W2 · C only if demand; low priority |

**Cross-family notes:** these devices usually differ only in EC namespace/WMI, audio
codec/amp, Wi-Fi/BT part, panel (some OLED, some portrait/rotated) and button aliases —
all of which the v1 device profile and S89 quirk layer can describe. Community profiles
are accepted first (S157 Community tier, no badge); PlayOS Verified needs conformance
evidence from an owned/borrowed unit. Strix Halo (AI Max+ 395/388) is a distinct APU
(Mesa/kernel support landed in 2026, TDP controls exist in Bazzite — verify on 7.4).

### 4.7 Gaming PCs, laptops and mini PCs (Wave 3+ / PC track)

| Class | Examples | Status | Wave / tier |
|---|---|---|---|
| **Intel PC (iGPU)** | ASUS ZenBook UX530 (S13 target), other Intel iGPU laptops/mini PCs | target builds in CI; on-device validation pending | W3 · C |
| **AMD desktop/mini PC (amdgpu)** | Ryzen APUs, AMD dGPUs (RDNA2–4) | generic AMD desktop image path (`amdgpu` only; no handheld EC) | W3 · C |
| **NVIDIA dGPU** | Any laptop/desktop with RTX 30/40/50 series | **not supported** — PlayOS binds no NVIDIA driver today (S13 disables nouveau/NVIDIA on Intel config); open kernel module + userspace path is a platform decision (ADR needed) | W4+/platform decision |
| **Console-form-factor PC** | Valve Steam Machine (Jun 2026), mini-PCs | see W5; desktop console experience is a PlayOS fit (controller-first boot) | W5 · C/V |

---

## 5. Phased roadmap

Priority logic: **(1) reuse of the existing ASUS bring-up → (2) upstream-SteamOS-clean AMD
→ (3) generic AMD community platform → (4) Intel platform → (5) Valve/Steam Deck and
discrete-GPU PCs**. Each wave ends with S157 registry entries at honest tiers and refreshed
[Supported Hardware Matrix](hardware-matrix.md) / `playos.dev/devices`.

### Wave 0 — ASUS ROG / Xbox Ally family (now → 2027 Q1; 3–5 sprints)

Targets: ROG Ally (already validated), **ROG Ally X**, **ROG Xbox Ally**, **ROG Xbox Ally
X**, **ROG Xbox Ally X20**.

- **Reuse:** ASUS EC/WMI (`asus-armoury`), ALC294/CS35L41 audio path, MediaTek/Intel Wi-Fi,
  `xpad` controller, existing Ally quirks. Most of the work is DMI identification,
  per-SKU tables (battery/TDP/charge limit, fan curves), Xbox button aliases (Xbox/View/
  Menu/Armoury/Command Center), new-APU PMF tables (Z2 A, Z2 Extreme) and the X20 OLED/HDR
  panel mode.
- **Deliverables:** profiles (`rog-ally-x`, `rog-xbox-ally`, `rog-xbox-ally-x`,
  `rog-xbox-ally-x20`), image target/variant mapping, S157 registry entries + `playos
  device check` evidence on owned units, S157 Verified where evidence exists; X20 needs a
  unit or a community contributor.
- **Business:** the Xbox Ally family is the biggest new console-branded handheld cohort;
  close to an ASUS OEM conversation once Verified evidence exists (S157/S155).

### Wave 1 — SteamOS-class AMD handhelds (2027 Q1–Q2; 4–6 sprints)

Targets: **Lenovo Legion Go S**, **Legion Go 2**, **Legion Go**, **MSI Claw A8**, **Acer
Nitro Blaze 8** (and Blaze 11 as profile).

- **Why first:** Valve/Lenovo already enabled these in Linux (SteamOS on Legion Go S and
  Go 2), so kernel 7.4 + Mesa 26.x should drive them; the new work is Lenovo/MSI/Acer
  WMI/EC (TDP, fan, charge limit), detachable-controller input and trackpad for Legion Go,
  OLED/VRR panels, audio and suspend quirks.
- **Deliverables:** vendor quirk modules + profiles; Verified evidence for at least Legion
  Go S/Go 2 and Claw A8; registry + devices page.
- **Reuse:** Z2 Extreme from Wave 0; generic AMD AMD64 image.

### Wave 2 — Boutique AMD handhelds, community-first (2027 Q2–Q3; 4–6 sprints + community)

Targets: **Ayaneo 3**, **GPD Win 5 / Win Mini / Win Max**, **OneXPlayer X1 Pro / F1 Pro /
OneXFly Apex**, **AOKZOE A1X/A2**, **Zotac Zone**, **Acer Nitro Blaze 7**, Ayaneo legacy
(2/Geek/Air/Slide/Flip), GPD Win 4.

- **Strategy:** ship a **generic AMD handheld image** with DMI detection + profile
  auto-selection + an S89 quirk layer, then accept community profiles (S157 Community tier)
  and spend PlayOS Verified effort only on devices with real user demand or donated units.
  Strix Halo (Win 5, Win Max 3, OneXFly Apex, Ayaneo HX 370) gets a dedicated APU validation
  pass (kernel 7.4 amdgpu, Mesa, TDP controls).
- **Deliverables:** generic image/defconfig + detection; profile template; quirk recipes
  per vendor (EC namespace, audio amp, Wi-Fi, panel rotation); community submission guide
  (S157 porting kit); registry entries with honest `community` tier.

### Wave 3 — Intel PC / AMD discrete-GPU desktop track (2027 Q2–Q3; 3–5 sprints)

Targets: finish **Intel PC** validation (ASUS ZenBook UX530 / S13), generic **AMD desktop
and mini-PC** image, and the **NVIDIA decision** (open kernel module + userspace + ADR, or
explicit "unsupported" statement on `playos.dev`).

- **Deliverables:** refreshed hardware matrix, Intel/AMD desktop targets, ADR for NVIDIA,
  desktop-session/Steam-Machine-class console experience evaluation (links to S20 parked
  browser/media and S135 desktop session).

### Wave 4 — Intel handhelds (2027 Q3–Q4; 5–8 sprints)

Targets: **MSI Claw 8 AI+ / Claw 7 AI+** (Lunar Lake, Arc 140V), **MSI Claw 8 EX AI+**,
**Acer Predator Atlas 8 / Atlas 8 Extreme** (Intel Arc G3/G3 Extreme, Oct 2026),
**OneXPlayer 3** (Arc G3 Extreme), **MSI Claw A1M** (Meteor Lake, community).

- **Prerequisites:** Intel graphics (`xe` DRM + Mesa Xe2/Arc G3), Intel SOF audio, Intel
  Wi-Fi/BT firmware, Intel PMF/TDP via vendor WMI (MSI/Acer), TMR-stick and dual-mode
  trigger mapping in profiles. This is a platform bring-up, not a device-by-device port;
  start from the S13 Intel PC target and kernel 7.4 + Mesa 26.x.
- **Risk:** Arc G3 is a brand-new 2026 Intel handheld SoC — confirm kernel/Mesa readiness
  on 7.4 before committing; if upstream is late, mark the devices `community`/`parked` and
  re-evaluate in Q4 2027.

### Wave 5 — Valve Steam Deck and console PCs (2027 Q4+; 3–4 sprints, community-first)

Targets: **Steam Deck OLED / LCD**, **Steam Machine** (desktop console), Steam Deck 2
watchlist.

- **Why late:** Steam Deck ships SteamOS (a competing console OS); users replacing SteamOS
  are a smaller, technically motivated audience. The port itself is attractive (`amdgpu`
  Van Gogh, `hid-steam` controller, standard panel/Wi-Fi/fan quirks), so treat it as a
  **community tier** showcase that demonstrates PlayOS is hardware-agnostic, not a
  first-party priority.
- **Steam Machine** exercises the discrete-AMD desktop path and the console-form-factor
  experience; candidate for a PlayOS Verified/desktop experiment after Wave 3/4.

---

## 6. What each device bring-up costs (checklist)

Use the S157 porting kit; every device needs:

1. **Identity & profile:** DMI match (vendor/product/board), `device-profile.toml`
   (`[device]`, `[input]`, `[display]`, `[capabilities]`), schema validation
   (`tools/validate-device-profiles.py`), runtime export (S87–S89).
2. **Image mapping:** defconfig/variant or generic-image detection; kernel config
   (DRM driver, sound, MMC, USB-C/DP, VRR if used), firmware packages in
   `playos-refdistro`, Mesa driver selection.
3. **Subsystem validation:** display (mode/refresh/VRR/brightness/rotation), audio
   (speaker amp firmware + routing), Wi-Fi/BT, controllers/touch/haptics/gyro(if present),
   power (battery, charge limit, TDP/platform_profile, thermal/fan), suspend/resume,
   fingerprint (optional), microSD (S140), overlay/OSK, game launch + sandbox.
4. **Quirks:** document every workaround (kernel cmdline, module option, WMI quirk,
   suspend wake source, audio amp init, panel rotation) in the device README and S89 quirk
   layer — not in ad-hoc scripts.
5. **Evidence:** `playos device check` deterministic report (`playos-device-conformance-v1`),
   boot timeline, perf sample; S157 registry entry at the honest tier; refresh
   `hardware-matrix.md` and the generated devices page.

**Rough effort scale (one agent + one unit + a few days of on-device time):**

| Work type | Estimate |
|---|---|
| Same-vendor/same-APU sibling (Ally X; Claw 7 AI+ vs Claw 8 AI+) | 0.5–1.5 sprints (profile + tables + one quirk pass) |
| Same-vendor new APU/displays (Xbox Ally/X, X20, Legion Go 2) | 1.5–2.5 sprints each (APU/panel + WMI + suspend pass) |
| New vendor/platform AMD (Legion Go, Claw A8, Nitro Blaze 8) | 2–3 sprints each |
| Boutique AMD device (community profile + quirks) | 0.5–1 sprint with a unit/contributor; profile-only may be hours |
| Intel platform bring-up (shared across devices) | 4–6 sprints once + 1–2 per device |
| Steam Deck (community tier) | 2–3 sprints |
| NVIDIA dGPU support decision | separate ADR + 3–5+ sprints if approved |

**Hardware lab priority (buy/borrow):**
1. ROG Ally — owned (reference).
2. **ROG Ally X** or **ROG Xbox Ally X** — ASUS 2025 family coverage.
3. **Lenovo Legion Go S (SteamOS SKU)** or Legion Go 2 — Lenovo coverage.
4. **MSI Claw 8 AI+** (Intel Lunar Lake) and/or **Acer Predator Atlas 8** (Intel Arc G3)
   — Intel coverage.
5. **MSI Claw A8** or Acer Nitro Blaze 8 — AMD Z2 Extreme cross-vendor check.
6. **Ayaneo 3 or GPD Win 5** — boutique/Strix-Halo validation (community donations can
   substitute).
Budget roughly 5–7 devices (≈€5,000–€8,000 list, less if borrowed/donated); re-check at
each wave since 2026 flagships stay expensive ($1,000–$2,000).

---

## 7. Verification and claims (ties to S157)

- **No device is "supported" without evidence.** Community profile → Community tier
  (honest caveats). Owned unit + conformance report + review → PlayOS Verified. Written
  OEM agreement + requirements/SLA/security/update/audit → PlayOS Certified (S157, operator/
  legal-gated, trademark-backed marks S154/S155).
- **Tier honesty:** ROG Ally starts as Verified once `playos device check` evidence is
  recorded; SDK/emulator/QEMU stay `reference`/`vm`; community profiles never carry a
  PlayOS badge.
- **Public page:** `playos.dev/devices` (S157-T6) renders the registry; this roadmap's
  waves are the planning input, not a public promise of dates. Planned devices are
  labelled planned on the website (S141 truth rules and Sprint 172 content rules).

## 8. OEM and market-development targets

| Vendor | Devices | PlayOS angle | First move |
|---|---|---|---|
| **ASUS / Microsoft (Xbox)** | ROG Ally, Ally X, ROG Xbox Ally/X/X20 | Console-branded handhelds; closest to Verified; existing Ally work | Verify Wave 0; later OEM conversation (S157 Certified) |
| **Lenovo** | Legion Go, Go S, Go 2, Go Beam | Already ships SteamOS SKUs (open to non-Windows OS) | Verify Wave 1; SteamOS device is the best proof |
| **MSI** | Claw A1M/A8/AI+/8 EX AI+ | Intel+AMD line-up; Linux handheld interest | Wave 1 (A8) + Wave 4 (Intel) |
| **Acer** | Nitro Blaze 7/8/11, Predator Atlas 8 | New Intel Arc G3 flagship; big screens | Wave 1/2 (Nitro) + Wave 4 (Atlas) |
| **Valve** | Steam Deck, Steam Machine | PlayOS is complementary console OS; hardware is upstream-clean | Community tier first (Wave 5) |
| **OneXPlayer, GPD, Ayaneo, AOKZOE, Zotac** | Boutique AMD/Intel models | Community profiles + SDK/Store distribution; small teams welcome a free console OS | Community programme (Wave 2), individual Verified with units |

**Partnership reality check:** OEMs require Secure Boot/production signing (S154/S155/S163
security & release operations), firmware/update story and support commitments before any
Certified agreement — those gaps are tracked in Lane V (S159–S163), S155 and S157. Free
user installation and community porting stay free regardless (S154/S157).

## 9. Risks and open questions

| Risk | Mitigation |
|---|---|
| New 2026 hardware (Intel Arc G3, Z2 Extreme refresh, X20 OLED) not upstream-ready on kernel 7.4/Mesa | verify upstream support before committing a wave; keep the generic platform path; mark honest `community`/`parked` status |
| Device fragmentation across boutique vendors (dozens of models) | generic AMD image + DMI detection + community profiles; Verified only where a unit exists |
| No access to a device (buy/borrow/donation) | wave gates on a unit or a trusted community contributor with evidence; device lab budget prioritised per wave |
| NVIDIA dGPU path is a big platform investment | explicit ADR; "Intel PCs with AMD GPUs first" (matches the public roadmap wording), NVIDIA decision deferred |
| Steam Deck/SteamOS competition and Valve's own OS | community tier, not a flagship; emphasise PlayOS console UX/Store/sandbox differences |
| Testing time and hardware cost | shared quirk modules and reusable APU/vendor stacks; reuse the dev MCP/device-farm (S41–S45, S161) for regression |
| Over-promising device support publicly | roadmap waves are planning input; only S157 registry tiers are public claims; `playos.dev/devices` generated from evidence |

## 10. Open questions for the owner

1. **Which wave next after Wave 0?** Recommendation: Wave 1 (Legion Go S/Go 2 + Claw A8)
   because SteamOS already proves upstream support and Lenovo ships a SteamOS device.
2. **Device lab budget:** approve ~5–7 units (or borrow) — priority list in §6.
3. **Intel commitment:** Wave 4 (Claw 8 AI+/Predator Atlas 8/OneXPlayer 3) needs an Intel
   machine and 5–8 sprints; approve after Wave 1/2 or start platform bring-up in parallel?
4. **NVIDIA:** confirm "AMD GPUs first, NVIDIA decision later" as the public line.
5. **OEM outreach:** when should the first OEM conversations start (after Verified
   evidence for Wave 0/1, and S155 entity + S157 agreement terms)?

## 11. Sources (verified 2027-01-02 unless marked)

- PlayOS: [hardware-matrix.md](hardware-matrix.md), [device-profiles.md](device-profiles.md),
  [Sprint 157](sprints/Sprint-157.md), `playos-reference-devices/*/device-profile.toml`.
- Wikipedia device specs: [ROG Ally](https://en.wikipedia.org/wiki/Asus_ROG_Ally),
  [ROG Xbox Ally](https://en.wikipedia.org/wiki/ROG_Xbox_Ally),
  [Lenovo Legion Go](https://en.wikipedia.org/wiki/Lenovo_Legion_Go),
  [MSI Claw A1M](https://en.wikipedia.org/wiki/MSI_Claw_A1M),
  [MSI Claw A8](https://en.wikipedia.org/wiki/MSI_Claw_A8),
  [Steam Deck](https://en.wikipedia.org/wiki/Steam_Deck),
  [Ayaneo](https://en.wikipedia.org/wiki/Ayaneo), [GPD Win](https://en.wikipedia.org/wiki/GPD_Win).
- GamingOnLinux 2025–2026 coverage: Bazzite device support (Ayaneo 3/AOKZOE A1X/MSI Claw
  A8/Legion Go 2, Aug 2025); GPD Win 5/Bazzite claim (Jan 2026); Legion Go 2 SteamOS (Jan
  2026); Acer Predator Atlas 8 Intel Arc G3 pricing (Jul 2026); Bazzite ROG Xbox Ally X20 /
  Predator Atlas support in testing (Oct 2026); Bazzite >100k weekly active devices (Oct
  2026); Linux kernel 7.4 (Dec 2026).
- Google News index (Dec 2026–Jan 2027 headlines): ROG Xbox Ally X20 reviews (OLED/TMR,
  $1,299), Acer Predator Atlas 8 reviews (Intel Arc G3 Extreme), Steam Machine launch
  (Jun 2026), Steam Deck 2 status (2027–2028 window), MSI Claw 8 EX AI+ (Computex 2026),
  OneXPlayer 3 (Intel Arc G3 Extreme), GPD Win Max 3 (Ryzen AI Max+ 395/388), Legion Go
  Beam (Nov 2026), Legion Go 2 (up to $1,999).
