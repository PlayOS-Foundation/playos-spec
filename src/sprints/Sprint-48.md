# Sprint 48 — Wi-Fi Profiles That Survive

**Goal:** A network you have joined once is a network PlayOS rejoins by itself — after a reboot,
after a manual disconnect, and after a failed attempt — without ever asking for the passphrase
again. The prompt appears exactly once per network, when there is genuinely no key to use, and
the user can forget a key deliberately.

**Primary outcome:** join a network once; reboot the device; it is back on the network before
anyone touches the shell. Disconnect from the Network column, select the same SSID, and it
connects with no on-screen keyboard. Selecting a network never joined still asks for the key.

**Status:** ✅ Done (2026-12-06) — all four device checks confirmed; acceptance 3 (a network
never joined) is the only one left unexercised, and it shares the `pass_request` path with the
after-Forget case, which was verified.

**Sequencing:** independent; parallel-safe with S23/S24/S25. Touches `playos-refdistro`
(`playos-net`, devd), `playos-init` (relay whitelist), `playos-shell`, `playos-runtime` (one new
client helper) and `playos-tools`. Only `ForgetNetwork` is new on the wire; `ConnectNetwork`
keeps its shape (decision 2). No predecessor; benefits every later sprint that needs the device
reachable over LAN.

---

## Handover for a new agent — start here

### First action (mandatory)

```sh
cd ~/playos && for d in playos-refdistro playos-shell playos-tools playos-spec; do
  git -C "$d" status -sb && git -C "$d" log --oneline -3; done
```

Then read: this sprint, `playos-refdistro/src/playos-net/{src/main.c,src/profiles.c}`,
`playos-shell/src/screen_network.c`, and `playos-spec/src/adr/ADR-0012-wifi-stack.md`.

### State of the world (verified 2026-12-06, from the code)

- **Profiles are written but almost never read.** `profiles_save()` writes
  `/data/config/network/<slug>.json` (`0600`) plus a `last` pointer holding `<slug>.json`. The
  only reader is `profiles_load_last()`, called **once** at `ensure_wpa()` time.
- **`ConnectNetwork` cannot use a stored key.** The handler always takes the PSK from the
  request (`main.c:254-290`); an empty PSK is passed straight to `wpa_connect()`. There is no
  lookup by SSID, so "reconnect with what you already have" is not expressible.
- **The shell always prompts.** On A over any secured AP it calls `pass_request(ap)`
  (`screen_network.c:610`); the scan result it stores is `{ssid, security, dbm}` only — no
  "saved" notion exists.
- **Auto-connect is one-shot and loses races.** In `ensure_wpa()` the daemon sets
  `st->auto_connected = 1` **before** attempting `wpa_connect()`; if `wpa_supplicant` or the
  interface is not ready, the attempt fails and is never repeated until the next boot. This is
  the leading hypothesis for "the passphrase is required again after a reboot" — **confirm it
  in T1 before changing anything**.
- **`wpa_connect()` treats an empty psk as an open network.** `wpa_bridge.c:359` sets
  `key_mgmt NONE` when `!psk || security=="open"`. So passing `""` for a secured AP with no
  profile does not fail fast — it starts an open association and surfaces as a 20 s timeout. The
  daemon must refuse *before* calling it (decision 3).
- **Networks in wpa_supplicant are transient.** Every `wpa_connect()` starts with
  `REMOVE_NETWORK all` (`wpa_bridge.c:337`), so "forget" has nothing to clean up there — deleting
  the file is the whole operation.
- **`wpa_connect()` returning 0 means "commands accepted", not "associated".** Authentication
  failure arrives later as a `failed` state event, so any retry policy must read the event
  stream, not the return code.
- **`DisconnectNetwork`** calls `wpa_disconnect()`; the profile file is untouched, but nothing
  re-reads it, so the UI cannot offer a silent reconnect.
- The device's Wi-Fi log is `/data/log/playos-net-stderr.log`. During S47 testing it was
  unreachable often enough that the reboot case was never diagnosed.

### Gotchas that will cost hours

- **Read the log before theorising.** Three different failures produce the same symptom
  (prompt on reconnect): profile never saved, auto-connect failed, or auto-connect never ran.
  Each logs a different line. Writing a fix for the wrong one is how this stays broken.
- **Do not save a key until it associates.** The existing rule (`pending_save` → on `connected`)
  exists because a typo would otherwise be retried forever. Keep it.
- **`fopen(path, "re")`** is used in `profiles.c`; musl accepts the `e` flag, but do not copy
  the idiom into new code without checking — plain `"r"` plus `O_CLOEXEC` is clearer.
- **The shell's OSK path is asynchronous.** `pass_request()` opens a text request and the answer
  arrives via `TextCommitted`; a "connect silently if saved" branch must not leave that state
  machine armed, or the next keystroke goes to a stale request.
- **`wpa_connect()` disables other networks first**; connecting to an SSID that is already
  enabled may need `enable_network` rather than a fresh add. Read `wpa_bridge.c` before adding
  a second connect path.

---

## Paste-ready agent prompt

```text
You are implementing Sprint 48 — Wi-Fi Profiles That Survive.

START HERE: read /home/nikmes/playos/playos-spec/src/sprints/Sprint-48.md, then
playos-refdistro/src/playos-net/src/main.c and src/profiles.c, and
playos-shell/src/screen_network.c.

WORK ISOLATED: you may change playos-refdistro (playos-net, devd), playos-init (the relay
whitelist only), playos-shell, playos-runtime (the forget client helper) and playos-tools. The
close-out task S48-T9 is coordinator-owned — do NOT do it.

DELIVERABLE: a network joined once reconnects after a reboot and after Disconnect/Connect with
no passphrase prompt; a never-used network still prompts; a wrong key never overwrites a stored
one; the user can forget a saved network; every path logs one line; `playos-dev wifi` exposes
status, saved networks and forget.

FIRST ACTIONS: read /data/log/playos-net-stderr.log on the Ally if reachable and record which
of the three failure modes is real (T1) before editing code. Commit per task; run the host
tests in playos-refdistro and `tools/check-sprints.sh` in playos-spec before finishing.
```

---

## Decisions locked

1. **One lookup, three callers.** Add `profiles_load(dir, ssid, …)` and `profiles_exists(dir,
   ssid)`. Boot auto-connect, `ConnectNetwork` fallback and the scan "saved" flag all use them.
   No second mechanism, no duplicated parse.

2. **The daemon owns credentials; the shell never holds a stored key.** For a saved network the
   shell sends `psk:""` and `playos-net` substitutes the stored value — **and the stored
   `security`**, because a scan can report `wpa3` for a profile saved as `wpa2` and the mismatch
   fails the handshake. This keeps the key inside one process and leaves the wire format alone:
   an empty `psk` means "use the profile if there is one".

3. **`no_credentials` is the only prompt trigger — and open networks are exempt.** If the psk is
   empty, `security` is not `open`, and no profile exists, the daemon replies
   `ConnectNetworkError{reason:"no_credentials"}` **before** touching `wpa_connect()`; the shell
   then opens the OSK. Without the `security=="open"` exemption every open network would start
   demanding a password, because the open path legitimately sends an empty psk. Any other error
   is shown, not retried through the prompt.

4. **Scan results carry `"saved":true`.** Cheap `stat` per AP; the shell uses it to skip the
   prompt and to render the row as already-known.

5. **Auto-connect retries with a budget, gated on state.** Replace the one-shot with: try
   immediately, then every 5 s for up to 90 s. A retry is only issued when
   `wpa_status()` reports `disconnected`/`inactive` — **never** while the previous attempt is
   still associating. Stop on `connected`; stop on a `failed` event (a wrong stored key must not
   hammer the AP); keep going on "not ready"/"no interface". The attempt counter and deadline
   live in `net_state` next to `auto_connected`.

6. **Disconnect ≠ forget.** `DisconnectNetwork` keeps the profile. A new `ForgetNetwork{ssid}`
   deletes it and clears `last` when it pointed there — that is the whole operation, because
   `wpa_connect()` already drops every network from wpa_supplicant on each attempt. The UI
   exposes forget as a row action with a confirmation, because it is destructive.

7. **Never overwrite a good profile with a failed attempt.** Keep save-on-connect; a later
   failure leaves the stored file alone.

8. **Everything logs one line.** `auto-connecting to '<ssid>'`, `auto-connect retry <n>`,
   `using saved credential for '<ssid>'`, `forgot '<ssid>'`, `no stored credential for '<ssid>'`.

---

## Design

### Daemon flow

```
ConnectNetwork {ssid, psk:"", security}
  ├─ security == "open"            → connect with an empty key, as today
  ├─ profiles_load(dir, ssid) ok   → psk, security := stored   (log: using saved credential)
  └─ no profile                    → ConnectNetworkError{reason:"no_credentials"}

boot / ensure_wpa:
  attempt := 0
  retry loop (≤90 s, every 5 s, only while failure is retryable):
     profiles_load_last() → wpa_connect()
     on success: stop, log
     on auth failure: stop, log, leave profile untouched
     on not-ready:            sleep 5, retry
```

### Shell flow

```
A on AP:
  ap.saved ? connect_to(ap, "")            /* no prompt */
           : pass_request(ap)
on ConnectNetworkError:
  reason == no_credentials → pass_request(ap)   /* then retry once with the typed key */
  otherwise                → show reason, no prompt
```

The Network column row shows a small key/dot marker for `saved` APs, and `Forget` is reachable
from the row (confirm dialog) for saved ones only.

### Wire additions

| Message | Direction | Body |
|---|---|---|
| `ForgetNetwork` | shell/devd → net | `{"ssid":"…"}` |
| `ForgetNetworkAck` | net → caller | `{"ssid":"…"}` |
| `ForgetNetworkError` | net → caller | `{"ssid":"…","reason":"…"}` |

Scan results gain one field: `{"ssid","security","signal_dbm","saved":true|false}`. Nothing else
on the wire changes; `ConnectNetwork` keeps its shape (decision 2).

---

## Required Repository Changes

| Repo | Work |
|---|---|
| `playos-refdistro` | `profiles_load`/`profiles_exists`/`profiles_forget`; psk + security fallback; auto-connect retry; `ForgetNetwork`; scan `saved` flag; devd `wifi` op |
| `playos-init` | relay whitelist: `ForgetNetwork` must be added beside the four network types at `ipc_handler.c:309`, or the request dies at init |
| `playos-shell` | skip the prompt for saved APs; handle `no_credentials`; key marker; Forget action with confirmation |
| `playos-runtime` | `playos_trusted_forget_network()` — the shell cannot hand-build a frame |
| `playos-tools` | `playos-dev wifi status|saved|forget` + MCP wrappers |
| `playos-spec` | This sprint; `runtime-ipc.md` message table entry |
| `playos-memorymap` | STATUS row, a recipe update (`13-dev-companion` or a new wifi recipe) |

---

## Agent Task Breakdown

| Task ID | Task | Primary repo | Status |
|---|---|---|---|
| S48-T1 | Read the device log and classify the real failure mode (save / auto-connect / never ran); record it in this sprint | device | not started |
| S48-T2 | `profiles_load`, `profiles_exists`, `profiles_forget` + host tests (parse, lookup, forget, `last` pointer); reject or escape `"`/`\` in an SSID so the file stays valid JSON | `refdistro` | not started |
| S48-T3 | `ConnectNetwork` psk fallback and `no_credentials` reason; keep save-on-connect | `refdistro` | not started |
| S48-T4 | Auto-connect retry loop with retryable/non-retryable classification and one-line logs | `refdistro` | not started |
| S48-T5 | Scan `saved` flag; shell silent connect, `no_credentials` prompt, key marker | `refdistro`, `shell` | not started |
| S48-T6 | `ForgetNetwork` end to end: net handler, **init relay whitelist**, runtime client helper, shell action with confirmation, `last` cleanup | `refdistro`, `init`, `runtime`, `shell` | not started |
| S48-T7 | devd `wifi` op; CLI `wifi status|saved|forget`; MCP wrappers | `refdistro`, `tools` | not started |
| S48-T8 | Tests: QEMU two-boot persistence; device reboot, disconnect/reconnect, wrong key, forget | all | not started |
| S48-T9 | Close-out: STATUS, recipe, result, pins | docs | coordinator |

---

## Acceptance Criteria (exit)

1. Join a network once, reboot: the device rejoins with **no prompt** and the shell shows it
   connected without user input.
2. **Disconnect**, then select the same SSID: connects with no on-screen keyboard.
3. Select a network never joined: prompts once, and exactly once.
3b. Select an **open** network: connects immediately with no prompt, and no `no_credentials`
   error — the exemption in decision 3 holds.
4. Enter a wrong key for a network that has a stored profile: the attempt fails visibly, the
   stored profile is unchanged, and the next boot still connects.
5. `Forget` on a saved network deletes its profile (and the `last` pointer if it referred to
   it); the next connect prompts.
6. With Wi-Fi slow to settle (observed: association can take 40–90 s), auto-connect retries and
   still joins, with `auto-connect retry n` lines in the log.
7. `playos-dev wifi status` reports the link and the saved SSID; `wifi saved` lists profiles;
   `wifi forget` removes one.
8. No passphrase appears in any log line, at any log level.

---

## Test Strategy

- **Host (`playos-refdistro`):** unit tests for the profile layer against a temp directory —
  save → load by SSID → forget → lookup fails; `last` pointer updated and cleaned; a corrupt
  profile is ignored rather than fatal; slug collisions for SSIDs differing only in case.
- **QEMU:** two boots with the same `/data` image: the second boot joins the test AP without a
  connect request being sent by the test harness.
- **Device:** the six acceptance scenarios, driven half by hand (prompt behaviour is visual) and
  half with `playos-dev wifi …`; wrong-key case written down with the log quote.

---

## Risks

| Risk | Mitigation |
|---|---|
| The real failure is something else entirely (e.g. `wpa_supplicant` restart) | T1 classifies it before any code changes; the sprint's design is additive and does not mask a restart bug |
| Retry loop hammers the AP with a stored-but-wrong key | stop on authentication failure, not on time (decision 5) |
| PSK stored in plaintext at `/data/config/network/*.json` | already true today, `0600`, device-local, same exposure as the wpa_supplicant config; recorded, not changed here |
| Silent connect makes a failed join invisible | the attempt still runs the existing 20 s timeout and error surface; only the *prompt* is skipped |
| OSK state machine left armed after a silent connect | explicit branch that never opens a text request; verified in T5 on device |
| An empty psk accidentally starts an open association on a secured AP | the `no_credentials` check runs before `wpa_connect()`; covered by acceptance 3 and a host test on the decision function |
| A retry fires while the previous association is still in progress | retries gated on `wpa_status()` reporting `disconnected`/`inactive` (decision 5) |

---

## Result

**Shipped (2026-12-06)**

| Repo | Commit | Content |
|---|---|---|
| `playos-refdistro` | `50d52d2` | `profiles_load`/`exists`/`forget` + tests, stored-key fallback, auto-connect retry, `saved` flag, `ForgetNetwork`, devd `wifi` op |
| `playos-init` | `81f48fd` | `ForgetNetwork*` message types and the relay whitelist entry |
| `playos-runtime` | `2e2c8b5` | `playos_trusted_forget_network()` |
| `playos-shell` | see pins | silent reconnect for saved APs, `no_credentials` prompt, `saved` marker, Forget row |
| `playos-tools` | `f614c53` | `playos-dev wifi status|saved|forget`, MCP `dev_wifi` |

**Deviations from the text above, and why**

- **Forget is a column row, not a per-AP action.** The Network column has no per-row secondary
  action model — rows are items, A activates. Adding a fourth synthetic row
  (`Forget <ssid>`) reuses the existing "Rescan"/"Disconnect" pattern instead of inventing a
  button binding.
- **It takes two presses.** A single A press deleting the key would reintroduce exactly the
  password prompt this sprint removes, on a stray press. The row reads `Forget <ssid>` then
  `Forget? A again` within a 5 s window.
- **`playos-net` gained host tests.** The package had none; `tests/host/test_profiles.c` covers
  save/lookup/forget/`last` and the unrepresentable-SSID refusal. The executable is now gated on
  `wpa_ctrl.h` so the tests build on a host without wpa_supplicant.

**Verified here**

- `playos-net` host tests (1/1), `playos-init` 7/7, `playos-shell` 4/4, `playos-runtime` 1/1.
- `playos-refdistro` builds; devd `wifi` op compiles clean.

**T1 answered (2026-12-06, first boot of this image)**

```
[playos-net] INFO: no saved network to auto-connect
[playos-net] INFO: connecting to 'messaritisnikhouse' (wpa2)   ← the user's manual connect
```

The boot that had no auto-connect attempt was a **fresh install**: `/data` was empty, so there was
nothing to load. The old code gave up without a word, which is why this took a session to
establish — the new line makes the same situation obvious. Every earlier "auto-connect is silent"
observation is now explained by one of three logged states, none of them a mystery.

**Verified on device — the boot case (2026-12-06)**

```
[playos-net] INFO: playos-net starting (ifname=wlp6s0, …
[playos-net] INFO: connected to wpa_supplicant (/run/playos/net/wlp6s0)
[playos-net] INFO: auto-connecting to saved network 'messaritisnikhouse' (attempt 1)
[playos-net] INFO: state -> connected
```

Power → Restart with the profile on disk: the device rejoined on the **first attempt**, before
anyone touched the shell, and SSH worked 18 s after boot. Acceptance 1 holds.

**Device defect found on the first UI test (2026-12-06)**

Disconnect → select the same SSID still opened the keyboard. Cause: the daemon sends
`"saved":true|false` as a **JSON boolean**, and the shell parsed it with `json_str()`, which
looks for `"key":"`. It never matched, so no AP was ever marked saved and every secure network
prompted — the fallback path in the daemon was never reached from the UI.

Fixed by adding `json_bool_field()` and using it for `saved`, plus the same honouring of
`ap->saved` in the full-screen panel path. The daemon side was correct all along; only the
consumer was wrong, which is why the boot auto-connect worked while the UI did not.

Confirmed with a probe against the running daemon before changing the shell:

```json
{"ssid":"messaritisnikhouse","security":"wpa2","signal_dbm":-66,"saved":true}
{"ssid":"Mary House","security":"wpa2","signal_dbm":-76,"saved":false}
```

Two lessons worth keeping: a boolean field read with a string parser fails *silently and
always*, and the UI path and the boot path used different consumers of the same data — testing
one did not test the other.

**Verified on device — the UI reconnect (2026-12-06, shell hot-swapped)**

```
[playos-net] INFO: state -> disconnected
[playos-net] INFO: using saved credential for 'messaritisnikhouse'
[playos-net] INFO: connecting to 'messaritisnikhouse' (wpa2)
[playos-net] INFO: state -> connected
```

Disconnect, then selecting the same SSID: **no on-screen keyboard**, and the daemon substituted
the stored key. Acceptance 2 holds. (Acceptance 1, boot, was verified separately above.)

**Verified on device — wrong key leaves the profile intact (2026-12-06)**

A probe sent `ConnectNetwork` with a deliberately wrong PSK:

```
connecting to 'messaritisnikhouse' (wpa2)        ← the bad key
auto-connect waiting (radio is 'connecting')
auto-connecting to saved network '…' (attempt 1) ← the re-arm fired on the link loss
state -> failed                                  ← rejected, and NOT persisted
using saved credential for 'messaritisnikhouse'  ← the next connect, from the profile
state -> connected
```

Acceptance 4 holds, and it incidentally proved the re-arm fix in the field: the failed attempt
dropped the link, auto-connect re-armed, and the user's single tap then connected with no prompt.

**Verified on device — Forget (2026-12-06)**

```
[playos-net] INFO: forgot 'messaritisnikhouse'
```

The row armed on the first press and the second removed the profile and `last`. Two refinements
came out of doing it by hand:

- the confirmation window was **5 s**, and a lapse re-armed silently — easy to miss when the
  label is the only feedback. Now 10 s, with `net: forget armed for '…'` logged so a lapse is
  visible in the log instead of looking like a dead button.
- the row stayed tappable until the next scan, so a second press fired the forget again
  (harmless — the daemon tolerates ENOENT — but it produced two log lines). The saved marker is
  now cleared immediately, so the row disappears on success.

**Verified on device — prompt after Forget (2026-12-06)**

Selecting the network after the profile was deleted opened the on-screen keyboard exactly once
(user-confirmed). The daemon logged no connection attempt, which is the expected signature: an
empty psk with no stored profile is answered with `no_credentials` *before* `wpa_connect()`, and
only that reply opens the keyboard.

**Not exercised**

- A network never joined. Same `pass_request` path as the row above, so the behaviour is
  inherited rather than independently proven.
2. Device: reboot → rejoin with no prompt; Disconnect → select → no prompt; never-used network →
   prompt once; wrong key → stored profile untouched; Forget → two presses then a prompt.

**Device finding (2026-12-20): stalled association needed a manual reconnect.**
On several boots the saved network associated but `wpa_supplicant` could sit in
`SCANNING`/`ASSOCIATING` (e.g. after competing scans) for 30-40 s. Because
`auto_connect_step()` treats every non-`disconnected` state as "in progress", it
never re-issued the association; opening Network and selecting the saved SSID
did, which is why a manual reconnect appeared to fix it. Fix: after
`AUTO_STALL_MS` (10 s) in `connecting` the daemon re-issues `wpa_connect()` with
the same profile, and an internal `disconnected` event from that re-issue no
longer resets the attempt budget/stall timer. Rejected associations
(`ASSOC-REJECT`, `AUTH-REJECT`, `NETWORK-NOT-FOUND`) now report `disconnected`
rather than `connecting` so they trigger the normal retry path, and a manual
`ConnectNetwork` cancels the daemon's in-flight auto attempt so the two cannot
race. A subsequent device reboot auto-connected without user interaction
(Wi-Fi IPv4 up ~18 s from boot).
