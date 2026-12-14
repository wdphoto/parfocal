# Parfocal

Parfocal gives the focused terminal more room in [Rex](https://www.superlogical.com/rex). For now, it works in local macOS sessions. Each column remembers its preferred split ratio. Panes expand vertically only.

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

<!-- Add the 22-second 720p demo link once the video is hosted. -->

**Parfocal is experimental.**

## Get started

1. [Set up Parfocal](docs/install.md) and stack two terminals vertically in a tab.
2. Open the command palette and run **Parfocal: Toggle Accordion**.
3. Switch panes to expand them. Drag a divider to set that column’s preferred height.

Run the toggle again to stop. Keep the tab active and unzoomed so Parfocal can restore the dividers it still controls. Manual edits take precedence.

If resizing pauses, run **Parfocal: Status**. If it shows **recovery pending**, toggle once to attempt a restore or choose **Keep current layout** to leave the dividers as they are.

[Supported layouts](docs/layout-contract.md) · [Recovery](docs/toggle.md) · [Update or uninstall](docs/install.md#update-or-uninstall) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
