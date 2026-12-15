# Parfocal

> **Experimental — pre-0.1.0.** Parfocal is under active development. You're welcome to try it, but expect breaking changes.

Parfocal expands the focused terminal in each vertical stack in [Rex](https://www.superlogical.com/rex). It works with one Rex app connected to a local macOS session.

Switch focus from **Editor** to **Tests**. Only the divider between them moves.

```text
      Editor focused                    Tests focused
┌───────────────┬────────┐        ┌───────────────┬────────┐
│ > Editor  80% │ Server │        │   Editor  20% │ Server │
│               │        │        ├───────────────┤        │
│               │        │   →    │ > Tests   80% │        │
│               │        │        │               │        │
├───────────────┤        │        │               │        │
│   Tests   20% │        │        │               │        │
├───────────────┴────────┤        ├───────────────┴────────┤
│ Logs                   │        │ Logs                   │
└────────────────────────┘        └────────────────────────┘
```

## Stack layouts

Combine different stacks side by side. Each column remembers its own expanded pane (`>`) and preferred height.

```text
      2-up              3-up              4-up
┌───────────────┬─────────────────┬─────────────────┐
│   Shell       │   Editor        │ > Server        │
├───────────────┼─────────────────┤                 │
│ > Editor      │ > Tests         │                 │
│               │                 │                 │
│               │                 ├─────────────────┤
│               │                 │   Worker        │
│               │                 ├─────────────────┤
│               │                 │   Cache         │
│               ├─────────────────┼─────────────────┤
│               │   Logs          │   Queue         │
└───────────────┴─────────────────┴─────────────────┘
```

By default, the expanded pane gets up to 80% of a two- or three-pane stack, or 90% with four or more panes. Smaller windows leave more room for the other panes.

## How it works

Parfocal is a Lua modification for Rex, not a replacement terminal. A palette
command starts a listener for one tab. When focus changes, the listener reads
the pane layout and moves the horizontal dividers in the focused stack. It
leaves column widths alone and never closes or recreates a terminal.

Drag a divider yourself and Parfocal treats that as your edit. When you turn
it off, it restores only the dividers it can still identify as its own.

To explore the code, start with the [layout rules](docs/layout-contract.md),
then follow a focus change through the [controller](lua/parfocal/controller.lua)
and [geometry planner](lua/parfocal/geometry.lua). The [architecture guide](docs/architecture.md)
explains how the listener starts, stops and recovers after a crash.

## Get started

1. [Set up Parfocal](docs/install.md) and stack two terminals vertically in a tab.
2. Open the command palette and run **Parfocal: Toggle Accordion**.
3. Switch panes to expand them. Drag a divider to set that column’s preferred height.

Run the toggle again to stop. Keep the tab active and unzoomed so Parfocal can restore the dividers it still controls. Manual edits take precedence.

If resizing pauses, run **Parfocal: Status**. If it shows **recovery pending**, toggle once to attempt a restore or choose **Keep current layout** to leave the dividers as they are.

[Supported layouts](docs/layout-contract.md) · [Recovery](docs/toggle.md) · [Update or uninstall](docs/install.md#update-or-uninstall) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
