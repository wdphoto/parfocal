# Parfocal

**Parfocal is experimental.**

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

Each column remembers its own preferred height. The 80/20 split shown here adjusts to fit the available rows.

## Get started

1. [Set up Parfocal](docs/install.md) and stack two terminals vertically in a tab.
2. Open the command palette and run **Parfocal: Toggle Accordion**.
3. Switch panes to expand them. Drag a divider to set that column’s preferred height.

Run the toggle again to stop. Keep the tab active and unzoomed so Parfocal can restore the dividers it still controls. Manual edits take precedence.

If resizing pauses, run **Parfocal: Status**. If it shows **recovery pending**, toggle once to attempt a restore or choose **Keep current layout** to leave the dividers as they are.

[Supported layouts](docs/layout-contract.md) · [Recovery](docs/toggle.md) · [Update or uninstall](docs/install.md#update-or-uninstall) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
