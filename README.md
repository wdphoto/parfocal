# Parfocal

A terminal focus accordion thing for Rex. I will make this usable soon.

## Get started

1. [Set up Parfocal](docs/install.md) and stack two terminals vertically in a tab.
2. Open the command palette and run **Parfocal: Toggle Accordion**.
3. Switch panes to expand them. Drag a divider to set that column’s preferred height.

For just one stack, start with **Parfocal: Toggle Focused Column** instead.
Use it again in another stack to add that column, or in a selected stack to
restore it and stop managing it. [How column selection works](docs/toggle.md#choosing-columns).

Run **Toggle Accordion** to stop the entire tab. Keep the tab active and unzoomed so Parfocal can restore the dividers it still controls. Manual edits take precedence.

If resizing pauses, run **Parfocal: Status**. If it shows **recovery pending**, toggle once to attempt a restore or choose **Keep current layout** to leave the dividers as they are.

Run `sh tests/check.sh` for [non-UI checks](docs/validation.md#local-checks).

**Layouts:** Use vertical stacks, sidebars or independent columns. The full-width bottom bar has a reported issue. See [layout examples and limits](docs/layout-contract.md).

[Recovery](docs/toggle.md) · [Update or uninstall](docs/install.md#update-or-uninstall) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
