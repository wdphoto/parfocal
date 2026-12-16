# Parfocal

A block focus accordion thing for Rex.

## Get started

1. [Set up Parfocal](INSTALL.md) and stack two terminals vertically in a tab.
   The install guide includes one optional example shortcut; none is installed
   by default.
2. Open the command palette and run **Parfocal: Toggle Accordion**.
3. Switch panes to expand them. Drag a divider to set that column’s preferred height.

For just one stack, start with **Parfocal: Toggle Focused Column** instead
(new; live verification is pending).
Use it again in another stack to add that column, or in a selected stack to
restore it and stop managing it.

Run **Toggle Accordion** to stop the entire tab. Keep the tab active and unzoomed so Parfocal can restore the dividers it still controls. Manual edits take precedence.

If resizing pauses, run **Parfocal: Status**. Follow its retry guidance: wait about a minute for an old relaunched client to drop, or end the other app’s sharing if one is still connected. If it reports **recovery blocked**, toggle once to attempt a restore or choose **Keep current layout** to leave the dividers as they are. Status is non-resizing, not filesystem-read-only; its timestamp and reasons are the last observation.

After the Rex app relaunches, wait about a minute for Rex to drop the old
connection, then toggle from that tab. The restore works only if the saved
layout and Parfocal's last dividers still match exactly. Otherwise, or for a record from
before 0.0.12, use **Keep current layout**.

Run `sh tests/check.sh` for non-UI checks.

## Supported layouts

Use vertical stacks, a sidebar beside a stack, or independent columns with
equal or different pane counts. Split left/right **first**, then stack
terminals within each column. Parfocal changes heights, not column widths.

A full-width bottom bar has a reported issue. Top bars and columns nested
inside a vertical stack are unsupported.

[Update or uninstall](INSTALL.md#update-or-uninstall) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
