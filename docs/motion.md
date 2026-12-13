# Stack transitions and motion — 2026-12-12

## December 13 follow-up

See [validation results](validation.md) for the current four/five-pane policy,
720p and 1080p sweeps, and rendered Snappy/Natural/Off comparison. The
measurements below predate those changes.

## December 12 live Mac sweep

Run sequentially from the checkout on the [checked baseline](rex-compatibility.md):

```sh
rex --autostart=false do tests/geometry.lua
for height in short normal tall; do
  python3 -B tests/stacks.py CLIENT "$height" || break
done
```

Each run uses the discovered-tab action in one disposable Mac window. Vary
height (740 pt, unchanged, 1120 pt requested), stack count (2→3→4→3→2),
column (left then right), nesting (extend bottom vs split first), focus and
input cadence. The other column has two terminals. Check native close of a
focused, test-created pane; Rex owns focus history. If focus crosses columns
on close, explicitly revisit the survivor rather than force focus in Lua.

Accept only if the focused pane is strictly tallest, neighbors get equal
planned weight and at least six measured rows, horizontal split and other
subtree stay identical during isolated operations, IDs stay ordered and the
original tree returns exactly on disable. Allow up to 2.4 s for convergence,
not a latency target. Compare Rex sizes against SIGWINCH logs in spawned
probe panes (not the initial shell). Each stage includes 101 rapid focus
requests followed by a check of the final target, not every intermediate frame.

Final two passes at each height: **6 × 87 = 522 layout checks**, including
60 bursts (6,060 focus requests), 24 added and 24 closed panes during
management, six exact restores. Observed focused rows / each neighbor:

| Height | 2-up | 3-up | 4-up |
| --- | --- | --- | --- |
| Short | 29 / 7 | 17–19 / 7–8 | 8–10 / 6–7 |
| Normal | 32 / 7–8 | 21 / 7–8 | 11 / 7 |
| Tall | 49 / 10 | 40 / 7–8 | 29–30 / 7–8 |

Earlier failures changed the implementation:

- At 28 usable rows the old rounding margin kept four panes equal. Now
  reserve half the per-pane surplus above six, capped at one row. No expansion
  when the total cannot exceed the minimum budget. This remains an estimate.
- During bursts, the server reported top focus with weights .667/.167/.167
  while the terminal sizes stayed 7/7/40, confirmed by the bottom PTY. Cause
  not established. Discovery mode now waits for a quiet period, normally 12 ms,
  increasing to 160 ms after eight queued notifications. Repeated events can
  postpone the pass until activity subsides. This mitigated the observed
  mismatch, not a guarantee against server or renderer races.

## Can Rex ease divider moves?

- [Mac settings](https://www.superlogical.com/rex/docs/reference/mac-settings#animation)
  and [actions](https://www.superlogical.com/rex/docs/reference/mac-actions#action-client-setting-interface-animation-style)
  document Snappy, Natural or Off; Reduce Motion overrides motion. Local stored
  style was `snappy`. No setting was changed. [Mac changelog](https://www.superlogical.com/rex/changelog)
  via MCP and Exa: preview.21 introduced spring motion for moves, splits and
  zooms, plus entry/exit effects. Preview.25 made smooth terminal resizing the
  Mac default. [Smooth resizing](https://www.superlogical.com/rex/docs/reference/mac-actions#action-client-setting-terminal-resizing-smooth)
  means same-frame text reflow, not a programmable easing curve. Local effective
  reflow preference and frame-by-frame divider motion were not verified.
- [session.resize_pane](https://www.superlogical.com/rex/docs/reference/api#sessionresize_pane)
  takes a ratio, no transition options. No documentation found promising
  automatic interpolation of API ratios. Latest Mac/server MCP releases did
  not announce such a feature. [Community smart-splits backend](https://github.com/rawnly/smart-splits-backend-rex/blob/13950be0566162a54d8e5225dadf6de2399e2ea4/lua/smart-splits-backend-rex/resize.lua)
  checked with `gh`: delegates a direction and amount, not an animation.
- Community MCP: [late zoom TTY sizes](https://discord.com/channels/1546797889009881158/1565335775657328690),
  [TUI flash on resize](https://discord.com/channels/1546797889009881158/1577739988735365174)
  and [slow resizing](https://discord.com/channels/1546797889009881158/1567395276745089204)
  are active Mac bug reports, not confirmed causes of our observations.
- Keep one request per changed divider. See [earlier two-pane easing
  benchmark](toggle.md#motion-benchmark-keep-instant-changes). No animation
  claims from the row measurements. Next visual test: window-only recording
  comparing one divider write with an actual split and zoom at high frame rate;
  track divider position separately from the focus border and PTY sizes.
