# Parfocal — local Mac action

The questionnaire calls for one command-palette toggle for the active Rex tab,
not a global shortcut or an always-on service. Startup persistence is deferred.

## Package layout (not yet installed)

Place a copy or symlink of this repository's **lua/** directory beside Rex's
`init.lua` under the name `parfocal`. The default Mac location is
`~/.config/rex/` unless overridden. The only proposed init entry is:

```lua
require('parfocal.action')(
  '/absolute/path/to/rex/config/parfocal',
  '/absolute/path/to/rex'
)
```

The second path is the CLI from `command -v rex`, not the Mac app executable.
Use absolute paths without `~`. Validate a staged config with
`rex --autostart=false config check PATH`. An installed entry would need a
config reload to appear as **Parfocal: Toggle Accordion** and **Parfocal: Status**. Before removing
it, toggle off in each managed tab while active, tiled, unzoomed and unshared.
Removing the entry alone does not terminate an existing runner. No live
config, reload, login item or shortcut is needed for the test below.

## Checking this tab

Run **Parfocal: Status** in the command palette for the active tab. Dismiss
the single result to return. This does not start or stop the controller.
The toggle also returns a snapshot, which can still be transitional; use
Status if the client does not display action results.

A sibling `.status` file records the latest transition, timestamp, Rex
revision and wrapper PID by atomic replacement. The timestamp is not a
heartbeat. Status probes the lifetime guard (serialized by `.probe`), not
the PID. A stale active or paused record with no guard reports an unexpected
exit. The last reason persists until the next start. This is not a journal.

## How it runs

`lua/action.lua` checks the action context and launches `lua/toggle.sh` via
`rex.exec.start` with detach. Each enabled tab has a shell wrapper and a
`rex --autostart=false do` Lua listener, not a visible terminal. A private
`~/Library/Caches/parfocal/SESSION-WINDOW` directory holds control markers. System Perl takes an advisory flock on a
persistent sibling `.guard` file inherited by the shell and CLI. Never unlink
the guard. An unlocked directory with a `managed` marker can be reused after
a crash; unmarked legacy directories are treated as potentially live. A second
invocation creates a stop marker and attaches a read-only CLI to wake the
listener via `client_connected`. There is no idle polling. Normal exit removes
the lock. Errors may leave a sibling `.log` file with CLI diagnostics.

The controller discovers all tiled terminal columns, including columns above
[a single full-width bottom terminal](resize-presets.md#kaiju-style-layout).
The width and bottom-bar dividers stay under user control. It prefers 80% with a
six-row neighbor target for two or three panes. Four or more use a 90%
ceiling and a three-row target. The controller debounces terminal size events
for 240 ms, ignoring rounding changes of up to two total rows and leaving
manual edits alone until focus changes. Compatible changes rebase the saved layout; retained
vertical split IDs keep their original ratio only while still managed. A new
split starts with its observed ratio. Changed columns forget their previous
focus; unchanged columns keep theirs. Minimized floats are ignored. Zoom, visible floating layers and inactive tabs
suspend writes. Extra non-CLI clients suspend writes; CLI writers cannot be
excluded. The original app detaching ends the runner without restoration.
Unsupported trees and non-terminal blocks pause the controller until the
next supported view. A changed app or layer ends the binding. After repeated
API errors or unstable revisions the controller tries to restore only owned,
unchanged dividers on a matching, safe layout, then stops. Disabling while
paused can leave dividers in place; check Status for a skipped restore. There is no recovery journal: forced
termination may leave ratios; restarting takes a fresh baseline. Manual
edits become the restoration baseline even after another focus change. Never remove a lock while a
runner is alive. Avoid competing writers, remote servers and shared sessions.

## Evidence — 2026-12-13

The [live palette and recovery checks](validation.md) used a temporary
configuration. The original file was restored and reloaded. After the separate
palette-only installation, `python3 -B tests/toggle.py CLIENT --installed`
reproduced startup failure with a minimized float. The fixed installed action
passed activation, focus changes, pause while visible, resume on minimize,
exact restoration and re-enable. This test invokes the registered action via
CLI with palette origin, not the GUI search field.

## Earlier evidence — 2026-12-12

```sh
python3 -B tests/toggle.py CLIENT
rex --autostart=false do tests/sharing.lua
python3 -B tests/workloads.py CLIENT pi 100 easing
python3 -B tests/workloads.py CLIENT vim 30 easing
```

`toggle.py` stages a module symlink and config in a temporary directory,
checks it, then invokes `rex do --action parfocal_toggle --origin palette` in
a disposable Mac window. Three consecutive runs passed after adding bounded
retries for unowned terminal sizes. It checks enable, disable, re-enable,
adding a third pane while managed, and restoring the surviving and new split.
This is a **script-local** action, not a live installed palette selection.
Sharing and app departure were tested with a simulated Rex API, not two Macs.
Closing panes has since been exercised in the live stack sweep; arbitrary moves remain unverified.

### Motion benchmark: keep instant changes

`tests/easing.lua` is an isolated two-pane fixture, not a production setting.
Each mode used six measured switches, a 41-switch burst, return and restore.
Median milliseconds from CLI focus command start to last observed probe
SIGWINCH per switch, not rendered frame latency:

| Requested motion | Writes per transition | Offline Pi | Vim |
| --- | ---: | ---: | ---: |
| Instant | 1 | 87.2 | 93.6 |
| 60 ms quadratic | 3 | 199.5 | 211.5 |
| 100 ms quadratic | 5 | 258.0 | 261.8 |
| 150 ms quadratic | 8 | 318.9 | 324.2 |
| 180 ms damped | 10 | 334.9 | 364.9 |

Recovered 2,822/2,822 and 867/867 numbered lines respectively at 146 columns.
The Pi draft accepted insertion. Requested frame counts did not translate to
equal numbers of TTY notifications. No claim about visual smoothness.
