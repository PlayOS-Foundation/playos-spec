# PlayOS Emulation and Simulation Support Roadmap

> **Status:** research/roadmap — 2027-01-02 (no sprint yet; the integration model is an
> explicit open decision, §5). Companion to [Device Market and Support Roadmap](device-roadmap.md),
> [Sprint 174](sprints/Sprint-174.md) (sandboxed glibc guest runtime), [Sprint 174 §G6
> follow-ups](sprints/Sprint-174.md), the Store/package contracts
> ([package-format.md](package-format.md)), [security-model.md](security-model.md),
> [game-window-contract.md](game-window-contract.md) and the licensing stack
> (`licensing.md`, S154).
>
> **Scope:** support and adoption of **console / handheld / retro-computer emulators and
> simulators** on PlayOS — policy, technical enablers, target systems (waves E0–E3),
> distribution/adoption, and the decision points the owner takes after E0.
>
> **Out of scope:** Nintendo Switch / current-gen console emulation (do-not-ship, §3),
> ROMs/BIOS/firmware/key distribution, Steam/Proton/Wine, the SDK’s QEMU “emulator
> profile” (dev tooling, unchanged), native source ports (Sprint 23 recipe) and VM
> hypervisors.

## 1. Why this matters

PlayOS is a console OS for PC hardware. Many players already own legally-saved libraries
from older consoles/handhelds/retro computers and expect a **modern console OS to play
them** in the same controller-first Library, with PlayOS’s overlay/OSK, saves, profiles,
cloud saves and Store — the way Steam Deck users run EmuDeck/RetroArch today. Emulation is
therefore a **player-acquisition and adoption feature** (and a Store category), but it is
also the area with the highest legal/optics risk: **the emulators are legal, the illegal
part is almost always the content** (ROMs, BIOS/firmware, keys). The roadmap separates
those cleanly and defers the “how” (dedicated emulator UIs vs Shell-launched per-game
entries) to a decision after the E0 policy + feasibility gate.

## 2. Where PlayOS stands (verified 2027-01-02)

| Area | State | Consequence for emulation |
|---|---|---|
| OS/runtime | musl-only rootfs, xdg-shell + EGL/Vulkan Wayland (no X11/Xwayland), ALSA (no Pulse/PipeWire), no D-Bus session, single foreground app/game model, overlay/OSK, reserved SYSTEM/QUICK at the compositor seat | RetroArch/SDL + PPSSPP SDL are plausible **musl-native**; Qt-GUI emulators need the **glibc guest runtime (S174) + Qt/GTK runtime (S174 G6)**; X11-only builds need the Xwayland decision (G6) |
| Launch/session | `playos-init` spawns a manifest game (`execl` with **no argv**), sandbox Landlock/seccomp/uid 1001, first-frame rule, lifecycle events, SIGTERM/SIGSTOP fallback | launching a ROM with arguments (Shell-launched mode) needs small init/manifest work; a dedicated emulator app runs today like any game |
| Sandbox | Landlock allowlist is game-dir/saves/cache/tmp + system libs; other `/data` trees denied | emulator content (ROM library on `/data` or microSD) needs a documented, scoped allowlist extension + user import flow |
| Storage | `/data` profiles, microSD (S140), cloud saves (S127), screenshots/gallery | ROM library location, per-profile save states/memory cards, optional cloud sync of saves |
| Store/packaging | `.gpk` `game` (S174 adds `runtime`), catalog-v1 strict, store worker install/verify/deltas, publisher self-service | emulator packages need an **allowlist/policy**, GPL source-offer compliance, a Store “Emulation” category, no ROM/BIOS uploads |
| Licensing | S154 machinery: `THIRD_PARTY_NOTICES`, `THIRD_PARTY_LICENSES/`, `check-license.sh`, CLA/DCO | every emulator/core is GPL/LGPL (some cores non-commercial — exclude); notices + source offer required |
| Legal-safe test content | no ROMs/BIOS in repos; local-only `galaga-psp` never ships; native raylib ports (recipe 23) are not emulation | E0 defines a **legal test-content pack** (open-licensed homebrew/free demos, OpenPS2BIOS, synthetic test ROMs) |
| Existing emulation features | none (no emulator packages, no Store category, no ROM import, no hotkey mapping, no dual-screen) | all of the above is roadmap work |

**2026–2027 legal context (checked 2027-01-02):**

- **Emulators themselves are legal software** in the EU and US (interoperability /
  reverse-engineering: *Sony v. Connectix*, *Sony v. Bleem!*; EU Software Directive
  2009/24/EC). RPCS3 (PS3, ~80 % compatibility), Vita3K (PS Vita), PCSX2, PPSSPP, DuckStation,
  Dolphin, melonDS and RetroArch are publicly distributed and active in 2026.
- **The illegal line is content/DRM:** console BIOS/firmware, ROMs/ISOs, encryption keys and
  decryption tools, and circumvention of protection measures (DMCA / EU InfoSoc TPM rules).
- **Nintendo current-gen is radioactive:** a Sept 2026 court ruling held Switch
  “circumvention devices” unlawful; Nintendo ran DMCA sweeps removing 200+ (Aug 2026: 400+)
  Switch emulator projects from GitHub in Nov 2026. **Do not ship Switch/current-gen
  emulators.**
- **Piracy optics matter:** the ESA asked in Oct 2026 for Anbernic-style retro handhelds to
  be listed as US “Notorious Market” piracy hubs (preloaded ROMs). Any PlayOS emulation
  feature must be visibly “no games included”.
- **Helpful 2026 developments:** **OpenPS2BIOS** (Oct 2026, open-source PS2 BIOS for PCSX2);
  PPSSPP runs without a BIOS; DuckStation/PCSX2/Dolphin don’t ship keys/BIOS.

## 3. Legal and content-policy prerequisites (gate E0 — do first)

These are **hard gates**; no emulation feature ships before E0 closes. The policy is
normative for the Store, packages, docs, website and the shell.

1. **Allowed:** open-source emulators and cores whose licences are OSI-approved (GPL/LGPL/
   MIT/zlib) and that ship **no** firmware/BIOS/ROM/key material; user-supplied, legally
   owned content.
2. **Never bundled, uploaded, linked or downloaded by PlayOS:** commercial ROMs/ISOs/game
   images, console BIOS/firmware files (PS1/PS2 BIOS, PS3 PUP, PSP/Vita firmware), encryption
   keys/decryption tools, pre-configured ROM packs, “free games” bundles. Store rejects
   emulator/publisher uploads that contain them.
3. **Do-not-ship platforms:** Nintendo Switch and current-gen consoles (and anything whose
   distribution is under active takedown/litigation); 3DS treated as high-risk until
   reviewed.
4. **User-supplied firmware:** a “bring your own firmware/BIOS” import flow (user copies
   files from their own hardware into the profile) with an explicit legal notice; never
   download Sony firmware. Open replacements (OpenPS2BIOS) preferred where available.
5. **Trademarks:** nominative descriptive use only (“PPSSPP — PSP emulator”); no
   Sony/Nintendo/PlayStation/PSP/Vita/PS3 logos or brand names in PlayOS product naming,
   Store categories, or marketing; attribution line (“PlayStation, PSP, PS Vita, PS3 are
   trademarks of Sony Interactive Entertainment; PlayOS is not affiliated with or endorsed
   by them”; similar for Nintendo/Sega/others).
6. **Licence compliance (S154):** every emulator/core passes a per-component checklist
   (licence, source availability, notices, no non-commercial clauses, no bundled
   firmware); `THIRD_PARTY_NOTICES`/`THIRD_PARTY_LICENSES/`, source-offer pointer,
   `make legal-info` and `check-license.sh` cover emulator packages; Store packages carry
   their notices.
7. **Store rules:** an **emulator allowlist** (first-party curated; publishers cannot upload
   emulators, ROMs, BIOS or firmware); an “Emulation” category; clear disclaimers in the
   Store, package descriptions and the website (“PlayOS does not include games, ROMs or
   console firmware”); a takedown/abuse process and contact (`abuse@playos.dev` once S153
   lands) for rights-holder notices.
8. **Optics/anti-piracy stance:** no ROM sites/links, no “play 10,000 games” marketing, no
   preloaded content in the OS image or demo events; legal content only in tests/CI.
9. **Counsel review** of the policy wording and the Store rules as part of S155; record
   lawyer-reviewed status like the S155 register.

**E0 deliverables:** `emulation-policy.md` (normative), Store allowlist + review checklist,
trademark attribution text, legal test-content pack list, disclaimer copy (website + Store),
takedown runbook.

## 4. Technical enablers and gaps

| Area | What emulators need | PlayOS today | Needed work |
|---|---|---|---|
| Runtime / toolkits | SDL/GL (RetroArch, PPSSPP), Qt (PCSX2/RPCS3/Vita3K/DuckStation/Dolphin), some X11 | musl only; S174 adds **glibc guest runtime**; no Qt/GTK; no Xwayland | E0 spike: RetroArch musl-native vs glibc runtime; PPSSPP SDL build; **S174 G6** Qt/GTK runtime + Xwayland decision before E2 Qt emulators |
| Packaging | emulator packages, cores, updates, runtime deps | gpk `game` (+ S174 `runtime`), allowlist absent | emulator package type/category rules, per-core packaging, licence notices, runtime dependency resolution (S174 store flow) |
| Input | controller mapping, hotkey combos (save/load state, fast-forward, reset, quit), keyboard/mouse for computer emulators | controller-first shell; reserved SYSTEM/QUICK consumed by compositor; no emulator hotkey layer | hotkey design that respects reserved buttons (e.g. SELECT+START menu; overlay-safe), per-system default mappings + remap, keyboard/USB/OSK for retro computers |
| Display | aspect/integer scaling, CRT/shaders, 60 Hz timing, rotation, (HDR?) | shell/compositor 120 Hz VRR panel; games draw fullscreen via EGL/Vulkan | emulator-side scaling/shader settings; optional refresh-mode control; no compositor change expected |
| Dual screen / touch | NDS/3DS dual screens, touch | single-output design; touch exists on Ally | **decision D4**: layout (side-by-side/picture-in-picture), input handling; or defer DS/3DS to a later wave |
| Audio | low-latency ALSA, sync | ALSA only (no Pulse/PipeWire) | verify RetroArch/PPSSPP ALSA path/latency; document settings |
| Storage / library | ROM library (internal/microSD), import from USB/SD, scanner, per-system folders, save states/memory cards, cloud saves | `/data` profiles, microSD S140, cloud saves S127; sandbox denies other `/data` trees | **library layout + scoped Landlock allowlist** for the ROM folder; importer (copy, verify hash, no download); save/state location in profile saves; optional cloud-save sync; storage budget UI |
| Shell integration | library tiles, launch with args/core, menu, overlay/OSK, screenshots, quit | single foreground app; `execl` no argv; overlay/OSK works via Wayland | depends on the **§5 integration model** (D1); quick-launch/args needs manifest+init `args` support (small) |
| Performance / power | 60 fps targets, TDP/perf profiles | S125 power/TDP aware runtime, S98 settings, S161 harness | per-system perf profiles (E1 60 fps on Ally target), benchmark harness |
| Sandbox / security | access ROM folder, firmware dir (user-provided), saves, core libs | Landlock allowlist + seccomp + uid 1001 | extend allowlist to the declared content dirs only; keep no-`/proc`/no-host-rootfs; emulator packages are sandboxed like games |
| Metadata / artwork | covers/titles, scanner DB | — | open-licensed metadata/artwork only (no copyrighted box art scraping); user-provided art allowed |
| Testing | legal test content per system | no emulation tests | legal homebrew/free-demo pack, OpenPS2BIOS, synthetic ROMs; QEMU + ROG Ally runs; no copyrighted content in repo/CI |

## 5. Integration model — deliberate open decision (gate D1)

The owner has asked to decide **after** the roadmap whether emulators are (A) dedicated
UIs/apps, (B) launched per-game from the PlayOS Shell (Library tiles), or (C) a hybrid.
The roadmap does not pick; E0 produces a short trade-off brief + a prototype of one
system each way.

| Option | What it is | Pros | Cons / needs | Effort |
|---|---|---|---|---|
| **A. Dedicated emulator UIs** | Emulator (RetroArch, PPSSPP, …) is a fullscreen PlayOS app launched from the Library; its own menus manage ROMs/cores | smallest shell change; emulator-native UX; upstream updates; works with any emulator UI | library/ROM management inside each emulator; no per-game Library tiles; PlayOS overlay/OSK still works via Wayland; controller-only navigation depends on emulator UI | low (packaging + launch + sandbox path) |
| **B. PlayOS Shell front-end** | PlayOS scans the user’s ROM library and shows per-game tiles; launching starts a libretro core/emulator with the ROM (needs a runner/frontend, args, metadata) | best console UX (one Library, one controller flow); uniform saves/cloud/screenshots; Store could list “supported systems” | biggest work: scanner/importer, metadata/art (licensing!), per-system config, runner/frontend (libretro frontend or CLI args), `execl` argv/manifest extension, ROM-library Landlock allowlist, dual-screen UI, per-game settings; maintenance | medium–high |
| **C. Hybrid** | A first (Dedicated app), then optional per-game quick-launch tiles for popular systems (or vice-versa) | ship fast, converge on console UX later; can start with RetroArch/PPSSPP and add Shell tiles for E1 systems | two UX paths to maintain; needs a clear rule for which systems get tiles | medium |

**Decision criteria for D1:** controller-only UX quality, time-to-first-release, maintenance
cost, legal surface (the Shell never becomes a ROM manager with piracy optics), saves/cloud
integration, and how much of the PlayOS Store/publisher model we want to expose. **Related
decisions:** D2 distribution (Store optional “Emulation” pack vs image bundle — recommendation
Store only), D3 first-wave systems (E1 list), D4 dual-screen/touch for DS/3DS, D5
firmware/BIOS import UX, D6 save-state cloud sync, D7 allowlist governance/takedown,
D8 Xwayland in scope (needed by some emulators), D9 budget/bounties for packaging and
community compatibility lists.

**Small technical fact worth deciding early:** `playos-init` currently execs the binary
with **no argv**; Shell-launched mode (B/C quick-launch) needs an optional manifest
`args`/`launch` descriptor (and a “runner” package), or the emulator must auto-load the
content from a per-title config — a ~1-day init/spec task, separate from the D1 choice.

## 6. System target matrix and waves

Risk = legal/optics + technical; “runtime” = what the emulator build needs. Waves are
planning order, re-scored after E0 (value/risk/effort, like `device-roadmap.md` §5).

| Wave | Systems / content | Candidate emulator (2027) | Risk | Runtime / needs | Notes |
|---|---|---|---|---|---|
| **E0** Policy + enablers + spike | — | — | — | policy (§3), allowlist, test pack, D1/D2 brief, RetroArch/PPSSPP prototype | **gate G-E0**: policy approved + spike report + decisions; no user-facing ship |
| **E1** Retro + handheld (first release) | NES, SNES, GB/GBC/GBA, Genesis/Mega Drive, Master System, PC Engine, Neo Geo, arcade subset; **PS1**; **PSP** | RetroArch + open cores; DuckStation/Beetle PSX; **PPSSPP** | low | musl-native RetroArch/PPSSPP if viable, else S174 glibc runtime; controller mapping + hotkeys; ROM import + scoped allowlist; save/state dirs; Store Emulation category + notices; legal test pack; Ally 60 fps targets | PPSSPP needs no BIOS; PS1 BIOS/own-dump notice (or HLE where supported); arcade ROMs are user-owned (no MAME ROMs) |
| **E2** Sixth/seventh gen + retro computers | **PS2**, **GameCube/Wii**, **NDS**, Dreamcast/Saturn, DOSBox, ScummVM, C64/VICE, Amiga/UAE, ZX Spectrum, MSX, Atari 8/16-bit | PCSX2 (**OpenPS2BIOS** or user BIOS), Dolphin, melonDS, Flycast/Mednafen, DOSBox-X/Staging, ScummVM, VICE, FS-UAE, etc. | low–medium | **S174 glibc runtime + G6 Qt/GTK runtime** (Qt emulators); D4 dual-screen/touch for NDS; performance/TDP profiles; metadata/artwork licence rules; firmware import UX (PS2 BIOS) | Dolphin has no keys; PCSX2 prefers a BIOS (use OpenPS2BIOS); NDS needs the dual-screen decision |
| **E3** Advanced (community / “bring your own firmware”) | **PS3**, **PS Vita** | **RPCS3**, **Vita3K** | medium (legal/firmware/patents/perf) | user-dumped firmware import UX (no downloads), Qt runtime, heavy perf on Ally, clearly-labelled advanced/community tier | GPLv2; no firmware bundled; high support cost; last wave |
| **Not supported** | Switch, current-gen; anything requiring bundled firmware/ROMs/keys | — | do-not-ship (§3) | — | DMCA sweep/court ruling 2026; revisit never without a major legal change |
| **Separate track** | PC games via Steam/Proton/Wine; PC emulators (86Box/PCem) | — | — | separate ADR/sprint; not emulation of consoles | do not fold into this roadmap |

## 7. Distribution and adoption model

- **Do not bake emulators into the install image.** Ship as **opt-in Store packages** under
  an “Emulation” category (curated allowlist; runtime deps auto-provisioned via S174) with
  explicit notices; this keeps the base image clean, avoids preloaded-ROM optics and puts
  GPL/Qt payload in packages. (D2 confirms; dev images may offer a demo pack.)
- **Store allowlist:** first-party-curated list of emulators/cores; licence+risk checklist
  per entry; no publisher uploads of emulators/ROMs/BIOS; versioned updates; source-offer
  notices; channels (beta/prod) like games.
- **Bring-your-own-content UX:** documented ROM folders (internal/microSD), import from USB,
  firmware/BIOS import with legal notice, example homebrew/test pack (open-licensed), no
  download features/links; guides on playos.dev.
- **Adoption levers:** Emulation category + curated “works on PlayOS” system list; per-system
  tested/verified compatibility lists (community-maintained, S173 programme — no copyrighted
  assets); controller mapping presets; save-state/cloud-save support; performance profiles;
  screenshots/gallery; tutorials; showcase with open-licensed homebrew; press/community
  outreach via S172 (approved calendar); community porting/verification of emulator builds
  (S173) and emulator-packager contributions.
- **Metrics:** systems supported + packages live; installs; controller-only playability;
  60 fps on Ally per system class; crash-free sessions; legal incidents/takedowns (target:
  zero); community contributions; Store ratings; emulation-category retention.

## 8. Workstreams and rough effort

| Workstream | Content | Effort (sprints) | Depends on |
|---|---|---:|---|
| W1 Policy & legal | `emulation-policy.md`, Store allowlist/rules, notices/trademark text, test-pack list, takedown runbook, S155 counsel review | 1–2 | S154, S155 |
| W2 Technical spike (E0) | RetroArch musl-native vs S174 runtime; PPSSPP SDL; hotkey/controller mapping design; ROM library layout + sandbox allowlist; `args`/launcher feasibility; D1/D2 brief + prototypes | 1–2 | S174 spec (not implementation) |
| W3 Emulator packaging | allowlisted emulator/core `.gpk` packages (E1 set), GPL notices/source, Store Emulation category, runtime dep flow | 2–3 | W1, S174 |
| W4 Library/import (depends D1) | ROM folder + importer, metadata (open sources), save-state dirs; Option B/C adds scanner + Shell tiles/runner | A: 1–2 · B: 4–6 | D1 |
| W5 E1 release | RetroArch/PPSSPP/PS1 playable on Ally, 60 fps targets, controller-only, test pack, docs, Store category | 2–3 | W1–W4 |
| W6 E2 release | Qt emulators on S174 glibc + G6 Qt runtime (PS2/GC/Wii/NDS + computers), dual-screen decision, firmware import, perf profiles | 4–6 (+ G6 4–8) | S174, G6 Qt runtime |
| W7 E3 release | RPCS3/Vita3K, firmware import UX, advanced tier, perf/support docs | 3–5 | W6 |

**Order of magnitude:** E0 + E1 ≈ 8–12 sprints after S174 (or partly parallel with it);
E2 adds 8–12 (including the Qt runtime); E3 adds 4–8. No emulation work should start before
the **S174 glibc runtime** lands if the Qt emulators are wanted; RetroArch/PPSSPP musl-native
could start earlier if the E0 spike proves them.

## 9. Gates and decisions (owner, after E0)

**Gates:** **G-E0** policy approved (S155 counsel) + spike report + D1/D2 decisions; **G-E1**
first wave legal + playable controller-only + Store category live; **G-E2** Qt runtime +
content library; **G-E3** advanced firmware platforms + advanced-tier policy.

**Decisions:** D1 integration model (A/B/C, §5); D2 distribution (Store opt-in vs image);
D3 E1 system list; D4 dual-screen/touch; D5 firmware import UX; D6 save/cloud sync; D7
allowlist governance/takedown; D8 Xwayland scope; D9 budget/bounties.

## 10. Risks

| Risk | Mitigation |
|---|---|
| Legal/DMCA (Nintendo/Sony) | §3 policy: no Switch/current-gen; no firmware/ROMs/keys; allowlist; takedown runbook; counsel review (S155) |
| Piracy optics (ESA/Anbernic precedent) | no ROMs/preloads/links; “no games included” everywhere; opt-in Store packages; legal content only in tests/CI |
| GPL/LGPL/non-commercial core compliance | per-component licence checklist; notices + source offer; exclude non-commercial cores; S154 checks |
| Qt/X11 dependency blocks emulators | S174 glibc runtime + G6 Qt/GTK runtime; E0 spike for musl-native RetroArch/PPSSPP; Xwayland decision (D8) |
| Controller/hotkey conflicts with reserved buttons | design hotkey layer around reserved SYSTEM/QUICK; per-system mappings; overlay-safe combos |
| Dual-screen/touch (NDS/3DS) not supported | D4: defer or implement layout; don’t promise DS until decided |
| Performance on ROG Ally | per-system perf targets, TDP/perf profiles, benchmark harness (S161); label heavy systems E2/E3 |
| Sandbox weakening to reach ROM folders | scoped Landlock rule for declared content dirs only; keep no `/proc`/no-host-rootfs; tests |
| Storage size / metadata copyright | user-managed ROM library, storage UI, open-licensed metadata/artwork only, user-provided art |
| Maintainer/community burnout | S173 porting programme, allowlist ownership, small wave scope, clear docs |
| Scope creep (Steam/Proton, 86Box, PC gaming) | separate ADR/track; out of this roadmap |

## 11. Related documents

- [Device Market and Support Roadmap](device-roadmap.md) (AMD/Intel x86 waves, value model)
- [Sprint 174 — Sandboxed glibc Guest Runtime](sprints/Sprint-174.md) (runtime package + compat root + SDK profile; G6 Qt/GTK/Xwayland follow-ups)
- [Package Format](package-format.md), [Security Model](security-model.md), [Game Window Contract](game-window-contract.md), `licensing.md`
- `playos-memorymap/emulation-roadmap.md` (memory-map summary)
- 2026 context (verified 2027-01-02, via GamingOnLinux / Google News headlines): Nintendo Switch “circumvention devices” court ruling (Sep 2026) and GitHub DMCA sweep (Nov 2026); ESA/Anbernic “Notorious Market” request (Oct 2026); OpenPS2BIOS (Oct 2026); RPCS3/Vita3K/PPSSPP/PCSX2 status reports (2026).
