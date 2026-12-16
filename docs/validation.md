# Parfocal validation

## Local checks

From the root run `sh tests/check.sh`. Requires macOS with /usr/bin/lockf,
Python 3, a POSIX shell, and the Rex CLI with its Lua 5.1 runtime and Rex JSON
helpers. The Lua invocations use `--autostart=false`; have a compatible Rex
server available. The script stages a temporary module link for the action
mocks. It exits nonzero on failure or missing prerequisites. It does not
launch a server, open windows, reload settings or run the optional live tests.
Run `python3 -B tests/install.py` separately for the committed checkout and
private cold-start servers, or add `--working-tree` for pending changes.

## 2026-12-15 — controller reliability and safe validation

Baseline: development `c0ee28f` already contained `5b6621f`. Mac 1.0.0
(build 2275), project CLI and connected server 1.0.1/API 31.

- `7a37416`: passed 3,744 geometry cases, sharing, bottom-bar and column
  simulations, shell syntax, isolated locks and installation. The simulated
  `.63 → .80 → .57 → .43 → .57` stop kept `.57` and removed the journal;
  the mixed stop restored only the other divider. At 50 rows late focus
  produced `.22/.78` (and its mirror). With both top panes focused in turn,
  early view reads and a transient size error ended at `.78/.78`.
- `e0cb478`: all eight groups in `sh tests/check.sh` passed in the working
  checkout and a clean local clone. Committed-HEAD installation, Python parsing
  and Swift type checks passed. Missing Rex made the runner fail; absent local
  capture source stopped motion before UI use. Simulated client mismatch and
  malformed records performed zero writes and kept the file. Valid previous
  generation recovery restored `.63` and removed the file. Simulated cleanup
  kept unrelated sessions, refused uncertain targets and reported failures.
- **Not run:** live drag/stop/re-enable, crash, column resize or palette runs,
  independent two-app tests, native window handoff and screen recording.
  No live fixtures were created; no live layout, journal or cleanup outcome
  is claimed. These checks require separate approval.

## Live checks

The [visible test fixture](workloads.md#reproduction) now prompts for manual
attachment and detachment of an explicitly created session. Never use a
session-list difference or the current main window as evidence of ownership.
The motion test also requires the optional local recorder. Both AX and
recorder discovery must identify the pinned window before each capture.

## Historical results — December 13, 2026

Local Mac build 2275, Rex CLI/server 1.0.1, revision 31. These are local
observations, not promises about other clients. Run live tests sequentially
from the repo root with a local Mac client label in `CLIENT`. Use only
disposable Rex windows. Do not interact with their layouts during runs.
The motion test also changes a global preference temporarily and needs screen
recording permission. Do not run it without approval.

## Adaptive sizing

```sh
python3 -B tests/stacks.py "$CLIENT" 720p
python3 -B tests/stacks.py "$CLIENT" 1080p
python3 -B tests/stacks.py "$CLIENT" 1080p rapid
python3 -B tests/lifecycle.py "$CLIENT"
```

Each full sweep passed 137 checks through 2→3→4→5→4→3→2 panes in both
nesting orders, including 101-request bursts, cross-column isolation and
exact final restoration. Server focus and weights were checked against owned
terminal dimensions and SIGWINCH logs in spawned probes.

| Frame | Four panes: focused / neighbors | Five panes: focused / neighbors |
| --- | --- | --- |
| 1280×720 | 14–16 / 4–5 | 7–8 / 4 |
| 1920×1080 | 35–36 / 4–5 | 27–29 / 4–5 |

The old six-row target sometimes yielded 7/7/7/7 at 720p despite correct
focus. With only 23 usable rows, five six-row panes are impossible. Keep
80%/six rows for two or three panes; use 90%/three rows for four or more.
These are caps and estimated budgets. Skip expansion without surplus. Allow
three rows of measurement error for dense stacks where Rex clamps tiny new
leaves, versus two for ordinary stacks. This does not relax the separate
checks on focused height or measured neighbor minima.

An earlier run observed a split with two equal largest panes and correct
focus. Another hit the inconsistent-size retry limit. A close also invalidated
a sampled block mid-read. The controller now retries unsettled samples for up
to 1.52 s and discards stale reads. In the rapid 1080p rerun the three new
splits had no settle waits. Focused rows from bottom to top: 27, 27, 28, 29,
28. This does not establish the cause of the old recording's apparent miss.

On 720p → 1080p → 720p without refocus, the two columns' top shares changed
from .738/.262 to .800/.200 and back to .744/.256. A manual .57 survived a
second resize, refocus and disable. Zoom, a tab round trip and a three-second
idle revision check passed. No polling loop is needed.

The [installed Mac resize and bottom-bar regression](resize-presets.md#verification)
also passed on this build, including direct switching between 720p and 1080p
and exact restoration of the native frame.

## Motion

`python3 -B tests/motion.py "$CLIENT"` captured only a verified disposable
window, sampled a red terminal stripe at 60 fps and compared three API writes
(.25→.75→.25→.75) per style. This is not a native frame drag. Timing is
approximate: recording-start callback vs video time zero plus frame sampling,
measured from CLI invocation, not a synchronized input-to-display benchmark.
Rerunning this optional test requires the local `demo/record.swift` helper,
which is no longer shipped.

| Style | Approximate ms to large rendered change | Probe SIGWINCH |
| --- | --- | --- |
| Snappy | 45, 32, 67 | 3 |
| Natural | 45, 32, 48 | 3 |
| Off | 62, 30, 65 | 3 |

All three jumped rather than tracing an easing curve. The red region sometimes
briefly shrank before expanding (one or two sampled frames). This indicator
includes terminal redraw, not just divider position. No clear benefit from Off;
restored and verified Snappy. Keep instant API changes, not extra Lua writes.

## Recovery and daily use

### Hardened Mac sign-off — 2026-12-15 UTC

Reran staged Toggle, process-crash recovery, lifecycle and independent-column
checks in separate disposable windows on Mac build 2275/API 31. Toggle passed
exact restoration and discovery of a new split; recovery preserved manual edits
and rejected stale Keep tokens. The six-pane run passed burst handling,
column isolation and selective restoration. Lifecycle passed reflow, a manual
ratio override, refocus, zoom, a tab round trip, idle and restoration at
1280×720 → 1504×846 → 1280×720. The larger frame fit the available display;
this was not a new 1080p or resize-preset test.

An independent code review found a missed overlap: a deferred resize could
be lost when focus size retries ran out. The new bottom-bar regression failed
before the fix and passed afterward with either column unsettled. The live
sweep was repeated after the fix. The original 1080p lifecycle ratio bound
still applies on displays that fit that frame.

The geometry, bottom-bar and sharing simulations, shell syntax, locks and
clean-clone install checks also passed. Cleanup passed separately after every
live fixture: all four original session IDs remained. The first lifecycle
attempts hit macOS's frame clamp when growing at the old origin; their
fixtures also cleaned up. No config reload, daily-driver test or independent
second-client test was performed.

### Installed Status picker — 2026-12-15 UTC

On Mac build 2275, server 1.0.1/API 31, a two-pane disposable session went
from a 0.500000 split ratio to 0.211538. Killing only its confirmed controller
process group left recovery pending. The real command palette opened
**Parfocal: Status**; its picker showed recovery pending and offered **Keep
current layout**. Selecting it cleared the recovery journal and reported
`Stopped: kept current layout`. The split tree and session revision (6) were
unchanged. No live configuration was edited or reloaded.

Cleanup passed: the disposable window and session were removed, and all four
original session IDs were present afterward. A first attempt stopped at the
UI hit test before choosing Keep; normal guarded recovery and cleanup passed
on that attempt as well. Independent second-client behavior was not tested.

### Earlier runs

```sh
python3 -B tests/locks.py
python3 -B tests/crash.py "$CLIENT"
rex --autostart=false do tests/sharing.lua
python3 -B tests/toggle.py "$CLIENT"
python3 -B tests/workloads.py "$CLIENT" vim 10 soak
python3 -B tests/workloads.py "$CLIENT" pi 10 soak
```

- A fake CLI retained the lock after wrapper death. Killing a real disposable
  controller group originally left the expanded ratio as a fresh baseline.
  With the recovery journal, the recovery toggle restored the pre-enable ratio.
  Manual edits, released ownership, invalid records, mismatched identities,
  changed topology, stale Keep tokens and explicit Keep were checked separately.
- The actual palette, using a temporary config and the selected **Parfocal:
  Toggle Accordion** entry, twice changed .50 to .262 and back to .50. The
  original config was compared byte-for-byte with its backup and reloaded.
- Each short soak ran about 35 seconds with 60 switches, six zoom cycles,
  stable child PIDs and a three-second idle check. Vim preserved 363/363 lines;
  offline Pi preserved 385/385, 387/387 and 382/382 in three passing repeats.
  No prompt was submitted. One earlier Pi run failed the final layout equality
  check; its cause was not isolated. A separate regression test reproduced a
  skipped restore on a concurrent revision change. Disable now rebuilds the
  plan once and skips any newly edited ratio. The last Pi run and lifecycle
  sweep passed after this change. This is not an all-day reliability test.
- Closing the disposable owner window stopped its listener with status 0.
  Simulated two-app pause/resume passed; live startup was observed refusing
  an unsafe client/owner state.
- In a live two-app run, all 12 shared samples held steady,
  focus applied on resume and the original 0.50 ratio returned. The background
  Mac copy also attached to an existing session, and the harness could not
  locate the fixture window for cleanup. The disposable session was removed
  manually. This was not a clean end-to-end pass.
  **Pending:** run `python3 -B tests/shared.py "$CLIENT"` with a separately
  connected second app, not another local copy sharing window restoration.
  Join only the printed session and detach when prompted. Require the final
  cleanup confirmation as well as the pause, resume and restore checks.
