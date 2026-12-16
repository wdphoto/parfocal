# Terminal workloads — 2026-12-12

Local Mac build 2275, server 1.0.1 API 31. Two vertical terminals at 165
columns. A Python probe records `SIGWINCH` and writes numbered lines in the
top pane. The bottom runs stock Vim without plugins or Pi with a temporary
home, empty credentials environment, tools and extensions off, `--offline`
and `--no-session`. The Pi draft is never submitted. The stream runs **next
to** the agent, not through it.

## Reproduction

From the repository root, with Python 3, Swift, Mac Accessibility access,
Vim, Pi and a connected Mac Rex client. Replace CLIENT with the label from
`rex client ls`. This is a visible integration test, not a headless suite.
Use a quiet desktop and run only one test at a time. The harness creates a
uniquely named session with `rex new`. At the prompt, open that session in a
**new dedicated Mac window** on the specified client. Do not reuse an existing
window. The helper pins the app, session and AX window ID; it refuses ambiguous
matches, preexisting windows and missing AX support. The test-only private
`_AXUIElementGetWindow` bridge is not required by Parfocal.

At the final prompt detach only the named fixture. Check for unrelated tabs
before closing any window. The harness never presses a window close button.
It ends only the verified detached session and checks the original session
IDs remain. Inspect any reported cleanup failure separately from assertions.
The short case temporarily requests a height of 740 points on that window.

```sh
python3 -B tests/workloads.py CLIENT pi 0 smoke short
python3 -B tests/workloads.py CLIENT pi 100 ratios short
python3 -B tests/workloads.py CLIENT pi 100 delays
python3 -B tests/workloads.py CLIENT vim 30 ratios
```

For each setting: initial expansion, six alternating focus requests, a
41-request burst, return to bottom, timed restoration. Each main sweep
produced 60 probe WINCH notifications, with stable width after attachment.
The controller logged 10 writes per trial including activation and restoration.
Each trial verified settled focus geometry after the burst and the original
ratio on expiry. The probe's row and column counts matched Rex's terminal
size after each isolated switch. The numbers below are measured cells, not
percentages multiplied by terminal height.

## Height sweep (12 ms delay)

| Requested share | Vim: 74 total rows | Pi: 36 total rows |
| ---: | ---: | ---: |
| 60% | 45 / 29 | 22 / 14 |
| 70% | 53 / 21 | 26 / 10 |
| 75% | 57 / 17 | 29 / 7 |
| 80% | 61 / 13 | 31 / 5 |
| 85% | 65 / 9 | 32 / 4 |
| 90% | 69 / 5 | 32 / 4 |

At 36 rows the last two requests yielded identical terminal sizes. The data
cannot establish a universal minimum. The 80% default works as a preference
but does not guarantee six visible rows. Next test a six-row budget with a
75% cap at this smaller size. Do not infer height from a transient or
unowned terminal, or continuously correct after every WINCH.

## Delay sweep (Pi, 74 rows, 80% → 61 / 13)

| Coalescing ms | Median command start → probe WINCH ms | Controller snapshot reads logged |
| ---: | ---: | ---: |
| 0 | 62.1 | 32 |
| 8 | 73.3 | 29 |
| 12 | 78.2 | 29 |
| 16 | 82.8 | 29 |
| 25 | 85.7 | 29 |
| 50 | 104.3 | 29 |

Six samples per median. Python monotonic clock before spawning `rex api call`
to last probe signal observed after 140 ms settling. Includes CLI launch,
transport, scheduling and PTY delivery; **not** native input-to-paint time.
Read counts exclude the startup session check. CPU time sampled with `ps`
just before expiry was 0.05–0.06 CPU seconds for the controller CLI process,
not total app, server or workload CPU. Keep 12 ms pending repeated trials.

## Output and limits

After freezing each stream, the full Rex text export contained exactly the
expected ordered sequence: 1,963 lines (short Pi), 1,946 (delay Pi), 582
(Vim). The Pi draft and Vim sentinel appeared in the last terminal-height
lines of exported text at every sampled switch. Appending to the Pi draft
worked after each sweep. An idle Pi smoke test also passed. These are text
and insertion checks, not pixel-level proof of cursor location or absence
of flicker. No live model generation, remote latency, long-running loads,
scrollback eviction, or simultaneous multi-client edits were tested.
