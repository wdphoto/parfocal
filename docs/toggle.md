# Parfocal v0.0.1 candidate — local Mac action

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
config reload to appear as **Parfocal: Toggle Accordion**. Before removing
it, toggle off in each managed tab while active, tiled, unzoomed and unshared.
Removing the entry alone does not terminate an existing runner. No live
config, reload, login item or shortcut is needed for the test below.

## How it runs

`lua/action.lua` checks the action context and launches `lua/toggle.sh` via
`rex.exec.start` with detach. Each enabled tab has a shell wrapper and a
`rex --autostart=false do` Lua listener, not a visible terminal. A private
`~/Library/Caches/parfocal/SESSION-WINDOW` directory acts as a lock. A second
invocation creates a stop marker and attaches a read-only CLI to wake the
listener via `client_connected`. There is no idle polling. Normal exit removes
the lock. Errors may leave a sibling `.log` file with CLI diagnostics.

The controller discovers all tiled terminal columns. It prefers 80% with a
six-row neighbor target. Compatible changes rebase the saved layout; retained
vertical split IDs keep their original ratio only while still managed. A new
split starts with its observed ratio. Changed columns forget their previous
focus; unchanged columns keep theirs. Zoom, floating layers and inactive tabs
suspend writes. Extra non-CLI clients suspend writes; CLI writers cannot be
excluded. The original app detaching ends the runner without restoration.
Unsupported trees or API errors stop it. There is no recovery journal: forced
termination may leave ratios or a stale lock. Never remove a lock while a
runner is alive. Avoid competing writers, remote servers and shared sessions.

## Evidence — 2026-12-12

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
Moving and closing panes under management still need live tests.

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
