# Parfocal — local Mac action

The command-palette toggle controls the active tab. Parfocal does not
start automatically. See [manual setup](install.md) for the full procedure.

## Package layout

Place a copy or symlink of this repository's **lua/** directory beside Rex's
`init.lua` under the name `parfocal`. The default Mac location is
`~/.config/rex/` unless overridden. Use the [protected registration block](install.md#install-or-repair)
in the config itself so a missing module cannot abort unrelated Lua imports.

The second path is the CLI from `command -v rex`, not the Mac app executable.
Use absolute paths without `~`. Validate a staged config with
`rex --autostart=false config check PATH`. An installed entry would need a
config reload to appear as **Parfocal: Toggle Accordion** and **Parfocal: Status**. Before removing
it, toggle off in each managed tab while active, tiled, unzoomed and unshared.
Removing the entry alone does not terminate an existing runner. No live
config, reload, login item or shortcut is needed for the test below.

## Choosing columns

With the tab accordion off, focus a terminal in a vertical stack and run
**Parfocal: Toggle Focused Column** (`parfocal_toggle_column`). Only selected
stacks follow focus and resize. Repeat in a different stack to add it. Repeat
in a selected stack to restore its confirmed ratios and remove it. Removing
the last selection stops the listener. Status shows the number selected.

Changing a stack’s membership, order or internal splits ends its selection
without resizing the replacement. A drag alone keeps the existing manual
height rules. Changes to other columns do not cancel an unchanged stack.
The single terminal in a sidebar or full-width bar cannot be selected.

**Toggle Accordion** stops all selections. To go from whole-tab mode to
column mode, stop the whole-tab accordion first. Neither mode starts
automatically. The column action refuses pending tab recovery: use **Toggle
Accordion** to attempt recovery or **Status** to keep the current layout.

Both actions use one tab guard. The column action passes the observed view
revision and focus ID. A running column listener accepts one pending request
via atomic rename and the same wake as Stop. A stale request never selects a
different stack. Check Status and retry after focus or layout settles.

## Checking this tab

Run **Parfocal: Status** in the command palette for the active tab. Dismiss
the status row to return. This does not start or stop the controller.
The toggle also returns a snapshot, which can still be transitional; use
Status if the client does not display action results.

A sibling `.status` file records the latest transition, timestamp, Rex
revision and wrapper PID by atomic replacement. The timestamp is not a
heartbeat. Status probes the lifetime guard (serialized by `.probe`), not
the PID. A stale active or paused record with no guard reports an unexpected
exit. The last reason persists until the next start. It is separate from the journal.

## Recovering after a process crash

Check **Status**. If recovery is pending, the next **Toggle** only restores
confirmed dividers, then stops. Toggle again to enable. If you prefer the
current layout, choose **Keep current layout** in Status to discard this
tab's record without a resize. Do not change the layout during recovery.

The runner atomically replaces a private JSON record under
`~/Library/Application Support/parfocal/SESSION-WINDOW.json`. It stores the
ordered baseline, app and layer binding and acknowledged ratios, not terminal
contents. A crash before an acknowledgement is recorded can leave a divider
expanded: a target alone does not establish ownership. A differing ratio
is left alone. An unsafe view, different identity or topology, or invalid
record blocks recovery and retains the file. Remove the obstruction and
retry or keep the layout. If Status reports a different Rex app, repeating
Toggle cannot transfer ownership. To abandon the saved ratios, select
**Parfocal: Status → Keep current layout**, then toggle again. This covers
process death, not power loss. Rex
does not provide conditional writes; a last-moment drag can still race a
resize, and an edit back to an identical ratio is indistinguishable.

Why keep the read-only wake? The existing per-tab listener can validate
and restore its own state. Killing by PID risks races and reuse. An all-tab
daemon couples failures, and app routing to actions registered in a separate
CLI is unverified. No cross-client registration or metadata feature is
required for this path.

## How it runs

`lua/action.lua` checks the action context and launches `lua/toggle.sh` via
`rex.exec.start` with detach. Each enabled tab has a shell wrapper and a
`rex --autostart=false do` Lua listener, not a visible terminal. A private
`~/Library/Caches/parfocal/SESSION-WINDOW` directory holds control markers. macOS `/usr/bin/lockf` takes an advisory FD lock on a
persistent sibling `.guard` file inherited by the shell and CLI. Never unlink
the guard. An unlocked directory with a `managed` marker can be reused after
a crash; unmarked legacy directories are treated as potentially live. A second
invocation creates a stop marker and attaches a read-only CLI to wake the
listener via `client_connected`. There is no idle polling. Startup publishes a marked directory by renaming a private
`.stage` sibling. Exit retires it the same way before removing its marker.
A failed cleanup leaves unknown files in that sibling; inspect them before
moving them aside. Status reports the obstruction rather than assuming
a listener is running. An unmarked public directory is never taken over. Errors may leave a sibling `.log` file with CLI diagnostics.

The controller discovers all tiled terminal columns, including columns above
[a single full-width bottom terminal](resize-presets.md#full-width-bottom-pane).
The width and bottom-bar dividers stay under user control. It prefers 80% with a
six-row neighbor target for two or three panes. Four or more use a 90%
default and a three-row target. See [row calibration](row-measurement.md).
Dragging a divider that resizes the selected pane sets that column's
preferred fraction for subsequent selections, subject to the same row limits.
An equal share or less clears the preference. Changing the stack structure
or toggling off resets it. The controller debounces terminal size events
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
paused can leave dividers in place; check Status for a skipped restore. Manual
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
