# Parfocal

**Parfocal is experimental.**

Parfocal expands the focused terminal in each vertical stack in [Rex](https://www.superlogical.com/rex). It works with one Rex app connected to a local macOS session.

```text
       Focus: editor                 Focus: tests
┌────────────────┬─────────┐   ┌────────────────┬─────────┐
│ editor         │ server  │   │ editor         │ server  │
│                │         │   ├────────────────┤         │
│                │         │   │ tests          │         │
├────────────────┤         │   │                │         │
│ tests          │         │   │                │         │
├────────────────┴─────────┤   ├────────────────┴─────────┤
│ logs                     │   │ logs                     │
└──────────────────────────┘   └──────────────────────────┘
```

Switch from **Editor** to **Tests** and only the left divider moves. Each column remembers its own preferred height.

## Get started

1. [Set up Parfocal](docs/install.md) and stack two terminals vertically in a tab.
2. Open the command palette and run **Parfocal: Toggle Accordion**.
3. Switch panes to expand them. Drag a divider to set that column’s preferred height.

Run the toggle again to stop. Keep the tab active and unzoomed so Parfocal can restore the dividers it still controls. Manual edits take precedence.

If resizing pauses, run **Parfocal: Status**. If it shows **recovery pending**, toggle once to attempt a restore or choose **Keep current layout** to leave the dividers as they are.

[Supported layouts](docs/layout-contract.md) · [Recovery](docs/toggle.md) · [Update or uninstall](docs/install.md#update-or-uninstall) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
