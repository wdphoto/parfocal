# Focus validation — 2026-12-12, Mac 2275 / API 31

Run `python3 tests/focus.py` from the project root with a running local Rex
server. No third-party Python packages. The driver creates fresh sessions with
90-second sleep processes, exercises focus, zoom, divider writes and window
switching, then kills only those sessions. The read-only Lua observer exits
by termination during teardown (Rex prints "interrupted"). No config changes.

## Variables and checks

- Independent: direct vs directional focus, target pane, active window, zoom,
  divider ratio, burst size and raw vs revision-filtered reads.
- Controlled: two vertically stacked blocks, initial bottom focus, local server,
  120 ms settling interval after each action. Idle sample ~1.1 s.
- Outcomes: notifications, snapshot reads, event/session identity, final view
  revision vs fresh control read, focus transitions, zoom and active flags,
  elapsed view call time using Rex os.clock (sleep probe advanced this clock).
  This is not input-to-paint latency.
- Every 10-switch sequence in both modes returned the expected focus. One
  directional switch generated two notifications but one focus transition.
  Idle and redundant focus produced none. Zoom toggles and divider changes
  preserved focus. Repeating 65% produced no event, contrary to the schema.
- Odd-length burst ensures the final pane differs from the starting pane.
  Raw: 41 notifications, 41 reads, 10 distinct revisions. Filtered: 41
  notifications, 12 reads, 12 distinct revisions. Both reached the expected
  top pane. Separate runs; counts depend on scheduling. Median/max view time
  across all event reads: raw 0.408/0.888 ms, filtered 0.452/0.849 ms.

## Native input (separate macOS automation run)

Temporary Swift driver, not part of the Python suite. Created a disposable
Rex app window and verified its unique session title and foreground status.
Alternated upper/lower clicks at 67% width and 32/78% height after AX hit
testing, then sent Command-Option-Up/Down to Rex. Verified alternating app
titles and block IDs: 10/10 clicks and 10/10 key chords, one event each,
revisions 20–39. PID-only mouse injection did not work; system mouse events
did. Closed the test window and removed its session.

Use the newest snapshot, not a replay of every focus step. Skip revisions
already covered by that snapshot. Never assume one event per interaction.
Not measured: physical divider drag, remote clients, redraw or TUI stability.
