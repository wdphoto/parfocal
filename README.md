# Parfocal

Parfocal gives the terminal you're using more room in [Rex](https://www.superlogical.com/rex)
on macOS. It moves the dividers in one vertical stack at a time. Your other
terminals stay visible, in order, with their processes running.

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

Each column remembers its selection. Drag a divider to set the expanded
height for that column. The other columns, their widths and a full-width
bottom pane stay put.

**Try it without Rex:** open [the prototype](prototypes/accordion.html)
locally in a browser. Press **3** for two columns, then use the arrow keys.
The animation illustrates the layout; Rex resizes in discrete steps.

## Get started

Parfocal is experimental. Use a local Mac session with one Rex app connected.
The [tested setup](docs/rex-compatibility.md) uses Mac build 2275 and Rex
CLI/server 1.0.1 (API 31). Remote servers and Windows are not supported.

1. Follow the [manual setup guide](docs/install.md). It links the checkout's
   `lua/` directory beside your Rex configuration and registers two actions.
   There is no installer, login service or default shortcut.
2. In a disposable tab, split a terminal **below** another. Open the command
   palette and run **Parfocal: Toggle Accordion**.
3. Switch between the panes. With enough space, the focused pane gets about
   80% of the stack, or 90% for four or more panes. Parfocal reduces that
   share when neighbors need more rows.
4. Run **Parfocal: Toggle Accordion** again to stop. Leave the tab active,
   tiled, unzoomed and unshared so Parfocal can restore the dividers it
   still controls. Manual edits take precedence.

## When the layout doesn't move

Run **Parfocal: Status** in the affected tab. Zoom, visible floats, an
inactive tab, unsupported layouts and extra app clients can pause resizing.
Return to a [supported layout](docs/layout-contract.md) to resume.

If Status shows **recovery pending** after a crash, the next toggle attempts
to restore confirmed changes and stops. Toggle again to start. Choose
**Keep current layout** instead to discard the recovery record without
moving dividers. Recovery cannot guarantee restoration if the layout or
app changed. Avoid other tools writing the same dividers concurrently.

[Operation and recovery](docs/toggle.md) · [Row sizing](docs/row-measurement.md) ·
[Update or uninstall](docs/install.md#update-or-uninstall)

## Development

Start with [the contributor guide](AGENTS.md) and [validation notes](docs/validation.md).
The optional [Mac window presets](docs/resize-presets.md) and recording tools
are separate from the accordion.

[Changelog](CHANGELOG.md) · [MIT license](LICENSE)
