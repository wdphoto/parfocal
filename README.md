# Parfocal

Keep your context. Expand your focus.

An experimental vertical accordion for Superlogical Rex. The focused terminal
gets up to 80% of its column (90% in stacks of four or more), subject to
the available rows. Its neighbors stay visible, in order, with
their original processes. Each column remembers its own selection.

**v0.0.5: Mac 16:9 presets, exact frame restoration and Kaiju-style bottom bars.**
The tab-scoped toggle is opt-in; no login service or startup activation. Open
[the interactive prototype](prototypes/accordion.html), press 3 for two
columns, then click panes or use the arrow keys. Animation is illustrative;
terminal divider moves will be discrete.

- [Manual install, update and uninstall](docs/install.md)
- [Supported layouts and structural dividers](docs/layout-contract.md)
- [Development and updates: no installer, Rex research and deferred design](docs/distribution.md)
- [Toggle, staged module layout, limitations and easing results](docs/toggle.md)
- [Live two-to-five-pane tests and native animation research](docs/motion.md)
- [December 13 validation, evidence and remaining risks](docs/validation.md)
- [Mac 16:9 presets, restoration and Kaiju-style bottom bar](docs/resize-presets.md)
- [Recording the 22.5-second build, live resize and five-pane results](docs/recording.md)
- [Rex capabilities and evidence](docs/rex-compatibility.md)
- [Proposed design and validation gates](docs/architecture.md)
- [Automated focus tests and results](docs/focus-tests.md)
- [Terminal workload results and reproduction](docs/workloads.md)
- [Changelog](CHANGELOG.md)

During early development, each completed milestone advances `0.0.N` by one.
We distribute Parfocal as source on GitHub, without an installer. The
[changelog](CHANGELOG.md) is the only release history. We group notable
changes under [Unreleased](CHANGELOG.md#unreleased) until they ship.

## Timed controller tests

Run `python3 -B tests/accordion.py` from this directory. It creates disposable
sessions and runs the controller in each, with no changes to init.lua.

`lua/accordion.lua` also supports a strict, timed test mode. The test driver supplies
`-s SESSION`, matching `sid`, `wid`, and a positive `seconds` duration
capped at 120. Specify a pair with `top` and `bottom`, or use `--args` with
`columns: [[A, B, C], [D, E, F]]` (full block IDs, left-to-right columns,
top-to-bottom rows). Every tiled block must appear exactly once in order.
Only the focused column changes; untouched columns keep their initial ratios
until visited. Each visited column remembers its selection. If there is a
full-width bottom pane, list it last as a one-pane column. Its divider and the
column-width dividers remain under user control. Expiry disables and
attempts restoration. Interrupting or killing the process does **not** restore.
Use only in isolated sessions, with one controller and no other writers.

The optional numeric `share` (greater than 0.5, at most 0.95) and `delay_ms`
(0–100) settings default to 0.8 and 12. Zero delay bypasses coalescing.
`minimum_rows` (default 0, disabled) reserves space for each neighbor using
owned terminal sizes. Set it to 6 to try the adaptive policy. It's an estimate,
not a hard minimum. See [column validation](docs/columns.md) for limitations.
No idle polling. Same-focus events leave manual divider edits alone. Inactive windows, zoom and visible floating layers
suspend writes. Changed topology or API errors stop the experiment. Restoration
is skipped if the current ratio no longer matches our last write or the target
is unsafe. App identity and terminal owners are checked before writes; CLI
connections are not exclusive and the server has no atomic revision guard.

## Geometry

`lua/parfocal/geometry.lua` has no Rex dependencies. `plan(root, focus, share)`
returns a list of vertical divider changes for one column (default share 0.8).
`restore(root, original, anchor)` plans a return to that column's original
ratios only when the ordered block and split topology matches. Keep the
original tree immutable. Both calls return an empty list for no changes or
`nil, reason` on rejection. Only direction, block IDs and ratio belong in
resize requests; previous ratio and split ID are local validation metadata.
The caller must check window, zoom, layers, ownership and stale revisions.

Run from the repository root:

```sh
# Pure calculations in Rex's Lua runtime, no layout writes
rex --autostart=false do tests/geometry.lua

# Integration: creates, resizes, restores and removes disposable sessions
python3 -B tests/dividers.py
```

The integration test checks both three-pane nesting orders and the two-pane
case. It reconstructs heights from server ratios, not rendered terminal rows.
It reverses each plan using the observed previous ratios; the separate restore
planner is exercised by the pure suite.
