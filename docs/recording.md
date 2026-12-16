# Recording Parfocal

The reference take is a silent, 22.5-second H.264 MOV at 1920×1080 and
60 fps (1,350 output frames). It demonstrates real Rex terminals, not the
HTML prototype. The recording tools are separate from the toggle and do not
install anything or change the default layout policy.

## Next demo: two stacks

Use a disposable Rex window with clean shells and no personal prompts.
Start with two columns split into stacks. Toggle the tab on, switch focus
within the left stack, then switch to the right. Hold long enough to see the
left stack stay put. Drag a stack divider, change focus and stop. Show that
the column widths and manual edit survive. Skip the bottom bar until it
passes the [layout checks](layout-contract.md). This is a shot list, not
a recorded result.

Before any capture, confirm a single app client, session ownership and the
native window ID. Abort on ambiguity. Review the clip and verify cleanup
separately. The older tour below has a different shot list.

## Reproduce the build

The demo scripts are kept locally in `demo/` and are not included in new
checkouts. The command below is for a checkout with those scripts present.
Run it from the checkout root with the intended local Rex window frontmost:

```sh
python3 -B demo/tour.py SESSION_LABEL --beat
```

Replace `SESSION_LABEL` with the active session label. This is **live UI
automation**: it moves the pointer, sends a system-wide Option-drag, changes
the window frame and can temporarily hide the sidebar. Use one local Mac app
client, an unshared session and an unobstructed display with at least 1920×1080
usable points. Leave the pointer, keyboard and window alone until it finishes.
Requires macOS 15+, Accessibility and Screen Recording access, Swift, Python 3,
Rex, FFmpeg and FFprobe. Run without Python optimization; checks use assertions.

`tour.py` creates a temporary logical workspace, not a new Mac window. It
checks the session, active workspace and exact block membership. Initial capture
lookup uses the Rex process and title; subsequent lookups use the window ID
because terminal titles change. Cleanup attempts to reselect the old workspace,
close only the known demo workspace and restore the sidebar and frame. A crash,
changed workspace or unexpected block can prevent cleanup. Check ownership
before removing anything left behind.

The export goes to `~/Movies/Parfocal-Drag-*.mov`. Raw captures, cursor art,
FFmpeg commands and compiled helpers live in a temporary directory. Review the
frames before sharing. Window-only recording excludes the desktop, not sensitive
text inside Rex. No microphone, system audio or model call is needed.

## What the viewer sees

- **0–8 s:** one centered 1280×720 window on gray. Open columns, then build
  the first two stacks. The timing grid is 120 BPM with subdivisions, not music.
- **8–10 s:** `drag.swift` uses CoreGraphics to Option-drag the bottom-right
  corner around a fixed center. The helper checks the target and final frame.
  An early attempt released before the frame caught up; the helper now waits
  and makes bounded corrections while the button is down.
- **10–16.5 s:** split the remaining column and build the four- and five-pane
  stacks. All panes are empty shells. New panes start in `/` to keep temporary
  paths out of the title bars.
- **16.5–22.5 s:** walk up the five-pane stack one pane at a time, sweep left
  and hold the final selection. Focus is driven by the Rex API, not mouse clicks.

The previous edit enlarged a small recording and cut to a larger one, causing
an apparent jump in text size. The new version uses one continuous ScreenCaptureKit
stream while Rex actually resizes. FFmpeg maps the fixed-size stream onto an
animated rectangle. The gray matte, rounded mask, shadow and eased pointer are
composited. The pointer is not a trace of physical input. Neither the 60 fps
export nor the continuous drag proves that Rex animates individual divider writes.
The capture does not depend on changing global macOS screenshot preferences.

## Evidence and limitations

In the reference run the native frame went from 1280×720 to 1920×1080 on the
same window. The rightmost column started with the bottom terminal selected.
We checked the four upward transitions in both the exported frames and the
terminal size API, in top-to-bottom order:

| Selected pane | Usable rows |
| --- | --- |
| 4 | 5, 5, 4, **27**, 4 |
| 3 | 5, 5, **28**, 4, 4 |
| 2 | 4, **29**, 4, 4, 4 |
| 1 | **28**, 4, 4, 4, 4 |

The demo requests 90% with a three-row budget, not the toggle's 80% and six
rows. Chrome and minimums limit expansion. A newly created terminal can briefly
report 24 rows before ownership settles. The tour checks focus and relative
height, not stability, pixel latency or a guaranteed row floor. A prior take
looked unresponsive on the right; the cause was not isolated. The new sequence
shows successful focus changes, not a production controller fix.

Other experiments: `--empty` is a shorter two-shot edit; `--quiet` adds offline
Pi and a synthetic dashboard and **may expose paths**. The no-flag
tour uses synthetic dashboards. `demo/film.py CLIENT 720p` is an experimental
separate-window capture, not the same-window workflow.

## Next validation

Extend `tests/stacks.py` through 4→5→4 with both nesting orders. Exercise every
focus position before and after resizing, compare settled PTY rows with the
layout, and check unchanged neighbors, identity, order and selective restoration.
Test both the standard and compact budgets before deciding whether to change
production sizing. Keep installed-palette and real shared-client checks separate
from this recording evidence.
