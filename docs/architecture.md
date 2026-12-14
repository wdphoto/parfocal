# Architecture and validation

## Phase 3 results — 2026-12-12, Mac 2275 / API 31

The two-terminal timed controller runs in `lua/accordion.lua`. The Python
suite (`tests/accordion.py`) checked steady switches, redundant focus, a
41-switch burst, zoom, manual divider changes, another active window,
restoration and fail-closed topology changes. In the normal run 63 events
led to 10 writes including initial sizing and restoration. No idle polling.

Separate temporary macOS AX/CoreGraphics automation targeted a disposable
Rex window. The client initially showed 50/50 despite a split request for
37%; explicitly set and verified 63/37 before the final trial. Alternated
10 clicks (16% and 91% window height) then 10 Command-Option-Up/Down inputs.
41 events, 22 writes: initial sizing, 20 alternating 80/20 changes, then
verified 63/37 restoration. Controller CPU time (`os.clock`, not wall time) per focus transition was 1.54–2.42 ms,
excluding the 12 ms coalescing timer, event delivery and rendering.

Not proven: interactive disable, abrupt exit restoration, concurrent CLI
writers, remote clients or TUI rendering. A second snapshot narrows but
cannot eliminate the final read/write race. Use only disposable sessions.

## Original design and gates

Start with a foreground, stoppable Rex Lua script scoped to one explicit
session and disposable window. No global bindings, polling or init.lua edits.
If a persistent script is unacceptable, revisit automatic mode before building it.

1. **Observe first, after approval.** In an isolated two-shell window record
   event count, revision, session context, active window, focused ID and view
   latency without logging terminal contents. Compare ten alternating clicks
   with ten native keyboard switches, repeated clicks on the same pane,
   manual drag, zoom, tab changes and rapid reversals. Record event order
   and callback delays. Compare raw counts against coalesced reads. Require
   correct final focus for both input paths, no cross-window attribution and
   acceptable latency. Stop if focus cannot be inferred reliably.
2. **Pure Lua planner.** Separate side-by-side columns, then accept only
   vertical trees of terminal leaves. Reject mixed subtrees. Give the selected
   leaf 0.8 and each other leaf 0.2/(n-1); singletons need no work. Postorder
   sum weights; each ratio is first child weight / total. Test both two-leaf
   selections, both three-leaf nestings, every focus position, larger trees,
   invalid shapes, independent columns and zero writes on a second pass.
3. **Separate approval for writes.** Initially two shells only. Guard session,
   active window, single-client ownership, unzoomed tiled state and stable
   split/leaf identities. Suspend on ambiguity, floats or topology changes.
   Save original ratios once, restore only on explicit disable with compatible
   topology and no conflicting manual edits.

Keep last observed snapshot revision per session, focus per window and selection
per column. Coalesce newer notifications into one pending refresh; ignore
revisions covered by a snapshot, not merely by a write response. Serialize
application, mark focus consumed before writing, and never reapply on unchanged
focus. This preserves manual drags and handles delayed self-events. Skip ratios
within tolerance. Revalidate before further writes; abandon stale plans.
No atomic revision precondition was found: a read/write race remains.
Suspend after repeated failures rather than retrying on every event.

Measure actual writes (at most one per changed divider), settling time and
idle event counts. Require no oscillation and reliable restoration before
testing TUIs for redraw, reflow, cursor and minimum useful rows. Defer
multi-column writes and adaptive sizing until those results are available.
