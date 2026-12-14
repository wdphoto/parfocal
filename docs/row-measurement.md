# Terminal row calibration · task #28

On Mac build 2275, CLI/server 1.0.1 (API 31), the current font and header
settings gave these **examples**, not guarantees. Each preset passed 137
checks including independent columns, focus bursts, splits, closes and
exact restoration. Numbers are text rows, largest first.

| Stack | 1280 × 720 | 1920 × 1080 |
| --- | --- | --- |
| 2 | 27, 8 | 47, 9 |
| 3 | 17, 7, 7 | 38, 7, 7 |
| 4 | 15, 4, 4, 4 | 36, 4, 4, 4 |
| 5 | 7, 4, 4, 4, 4 | 28, 4, 4, 4, 4 |

Run `python3 -B tests/stacks.py CLIENT 720p` and repeat with `1080p`
in disposable windows. Other fonts, header modes, Retina vs non-Retina and
Windows remain unverified. No profile settings were changed.

## What Rex reports

`com.superlogical.terminal.size` gives rows, columns, owner and optional
cell pixel dimensions. Neither that API nor the inspected session view
and block-description schemas gave the header height or complete usable
pane pixel bounds. [Mac pane header settings](https://www.superlogical.com/rex/docs/reference/mac-settings#setting-panes-pane-header-behavior)
control visibility, not a documented fixed height.

With n panes, leaf fraction f, measured leaf rows r and summed rows R,
a shared overhead h would imply r + h ≈ f(R + nh). Solving gives
h ≈ (fR − r)/(1 − nf). Equal panes have zero denominator; near balance a
single rounding row dominates. Do not fit h automatically from one frame.

## Defaults and overrides

Use four overhead rows per pane and two rows of measurement tolerance.
Dense stacks also try three overhead rows and allow up to three rows of
tolerance. Inconsistent measurements pause sizing rather than forcing a
ratio. Check **Parfocal: Status** for the reason.

Only if you have measured your own profile, supply an optional third
argument to the [action registration](toggle.md), for example
`require('parfocal.action')(root, cli, {chrome_rows=3})`. This integer
(0–12) replaces both the normal and compact overhead estimates for
validation and the neighbor cap. It is not a font size or a header setting.
Omit it for the tested default. Disable existing controllers first.
