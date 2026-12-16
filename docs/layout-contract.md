# Which dividers can move?

Use an active, unzoomed local Rex tab with tiled terminals. Parfocal changes
pane heights within a column, never column widths. The letters below are
terminals. Lines show how Rex split the tab, not preferred sizes.

## Supported layouts

```text
Stack       Sidebar + stack     Two stacks       Uneven stacks
+---+       +---+---+           +---+---+        +---+---+
| A |       |   | B |           | A | C |        | A | D |
+---+       | A +---+           +---+---+        +---+   |
| B |       |   | C |           | B | D |        | B +---+
+---+       +---+---+           +---+---+        +---+ E |
                                                 | C |   |
                                                 +---+---+
```

For multiple columns, split left/right **first**, then split each column
above/below. A grid built as two rows split left/right looks identical but
has a different split tree and is unsupported. A single terminal in a column
has nothing to expand. A bottom terminal inside one column is an ordinary
stack member, not a fixed bar.

[Whole-tab mode](toggle.md) follows focus across stacks. Focused-column
mode manages only the stacks you select; its live verification is pending.

## Full-width bottom bar — reported issue

```text
+---+---+
|   | B |
| A +---+
|   | C |
+---+---+
|   D   |
+-------+
```

Don't rely on this layout yet. The planner recognizes one specific tree:
a root split above/below, with columns above and one terminal below.
Only B and C should accordion. D is not an expansion target. Parfocal
should leave its divider alone; Rex can still scale D with the window.
The [earlier Mac result](resize-presets.md#verification) and
[simulation](../tests/bottom-bar.lua) do not explain the current report.

## Outside the contract

A full-width top bar, a sidebar beside an entire bottom-bar layout, or a
horizontal branch inside a stack is outside this contract. Do not infer new
independent stacks under those branches. A horizontal split inserted into
a running stack could then silently change which dividers are owned rather
than suspending writes. Keep those trees unsupported until structural roles
are explicit. See the positive and negative cases in `tests/geometry.lua`.

## How to verify a new layout

1. Start with the bottom bar. Record the build, toggle mode, split order,
   focused pane and expected versus observed movement. Compare a sanitized
   split tree with the diagram. Distinguish refusal to start, failure to
   expand an upper pane and movement of the bar itself.
2. Reproduce offline. Test both modes, focus across columns and the bar,
   frame resizing, manual drags, topology changes and stop. Check every
   write, not just final ratios: no structural writes, no stale restores.
3. Verify the same sequence in an approved [disposable session](validation.md).
   Record the build and results before changing the support status.
4. Evaluate a top bar, then a sidebar beside a bottom-bar group, then nested
   columns. For each, define which dividers belong to stacks and add a
   look-alike that must refuse writes before widening the planner.

## Implementation notes

Keep the first terminal ID as the selection key. Removing it resets the
selection. A root split ID would not identify single terminals and can
survive a change of membership. Restoration separately checks ordered
topology and divider IDs, not just this selection key.
