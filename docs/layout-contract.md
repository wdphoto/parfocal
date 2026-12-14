# Which dividers can move? (task #27)

**Vertical stacks only.** A horizontal divider that separates columns never
moves. Each column can be a single terminal or a tree of vertically stacked
terminals. Sidebars and a 2×2 grid already work. The one extra structural
case is a single full-width terminal beneath the columns. Its height stays
fixed. A lone terminal under just one column is a stack member, not a
distinguishable fixed panel.

A full-width top bar, a sidebar beside an entire bottom-bar layout, or a
horizontal branch inside a stack is outside this contract. Do not infer new
independent stacks under those branches. A horizontal split inserted into
a running stack could then silently change which dividers are owned rather
than suspending writes. Keep those trees unsupported until structural roles
are explicit. See the positive and negative cases in `tests/geometry.lua`.

Keep the first terminal ID as the selection key. Removing it resets the
selection. A root split ID would not identify single terminals and can
survive a change of membership. Restoration separately checks ordered
topology and divider IDs, not just this selection key.
