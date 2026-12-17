# Contributing

Parfocal resizes panes in someone's live terminal session. Read this before
you change the controller or the wrapper. Open pull requests against `main`.

## Code map

- `lua/action.lua` registers the palette actions. `lua/platform/macos.lua`
  runs `lua/toggle.sh`, which handles startup, the per-tab lock, stop and
  column requests, and status probes.
- `lua/accordion.lua` starts `lua/parfocal/controller.lua`. The controller
  handles events, ownership, pauses and restoration. Rex is passed in, so
  tests can use a fake.
- `lua/parfocal/geometry.lua` plans divider changes without calling Rex.
  Sizing and timing defaults are in `lua/parfocal/policy.lua`.
- `lua/parfocal/journal.lua` records confirmed ownership for crash recovery.
- Non-production tracked files: `diagnostics/focus.lua` (read-only probe),
  `mac/recording.swift`, `prototypes/` (design sketches) and
  `tests/window.swift` / `tests/easing.lua` (optional Mac/benchmark tools)
  are not loaded by the product.

## Invariants

1. Write only the vertical dividers inside a stack of terminal panes. Never
   write a structural divider (a column boundary or a full-width bar), and
   never reorder, recreate or close a pane. Rex may scale bars when the frame
   changes; Parfocal never resizes them.
2. Recheck the view, client, owner, focus, revision and divider before every
   write. An event alone does not prove a write is safe. Never replay a stale
   plan. A divider that changed by preflight blocks the write. Rex API 31 has
   no conditional resize, so a drag between that check and the write can
   still race.
3. A manual edit releases ownership. While running, the controller may rebase
   onto a compatible topology change. Recovery restores a divider only if the
   binding, the saved ordered topology and the last confirmed ratio all
   match; a surviving split ID is not enough. Journal a ratio only after Rex
   acknowledges the write.
4. The listener inherits the lifetime guard. Never unlink the persistent
   `.guard` file, even when it looks idle, and never delete a pending recovery
   record to make a test pass. Per-tab guard, probe and last-status files are
   intentionally retained across tabs; a tab's own next start replaces its
   status and log, and diagnostics are kept while its recovery record exists.
   Accumulation across closed tabs is intentionally retained, not pruned.
   Stop pre-upgrade listeners before updating: if Caches is purged while an old
   listener holds only the legacy guard, that listener becomes undetectable.
   Mixed-version wrapper invocation after a purge is also unsafe; finish the
   upgrade or stop all listeners first.

## Checks

Run `sh tests/check.sh` from the repository root. It needs macOS,
`/usr/bin/lockf`, Python 3 and the Rex CLI with a compatible server. It runs
simulated tests only: no windows, config reloads or layout changes.

`python3 -B tests/install.py` clones **committed** `HEAD`, using temporary
configs and private servers. Use `--working-tree` to test uncommitted changes.

## Live tests

Most other scripts in `tests/` drive real Rex windows. Before running any of them:

1. Get explicit approval from the person whose Rex you're using. The same
   applies to reloading config or changing settings: don't do it just to test.
2. Record the IDs of their existing sessions.
3. Create a disposable session, then verify that session and its native
   window before any change and again before teardown. A new session in a
   list is not proof of ownership.
4. Run tests one at a time.
5. Afterward, confirm every original session remains. Report cleanup failures
   separately from test results.

Keep the Lua compatible with 5.1, the version embedded in Rex. Record notable
changes under **Unreleased** in [CHANGELOG.md](CHANGELOG.md).
