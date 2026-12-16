# Mac resize presets and bottom bar

Parfocal does not resize the native window itself. The optional [Mac helper](../mac/recording.swift) provides two Rex actions that work alongside the accordion:

| Shortcut | Preset | Frame on a display that fits |
|---|---|---|
| Option+Cmd+1 | Demo | 1280×720 |
| Option+Cmd+2 | Recording | 1920×1080 |

Both dimensions are macOS **points**, not Retina pixels. If the current display's usable area is too small, the helper centers the largest 16:9 frame that fits without exceeding the preset. Press the current preset again to restore the pre-preset position and size. Switching presets doesn't replace the original frame.

The helper targets the local Rex app's focused, ordinary, non-full-screen window. Some Rex windows on build 2275 don't expose `AXIdentifier`; in that case the helper checks the Accessibility window and matches it to a unique WindowServer ID using PID, bounds and title. It refuses ambiguous matches rather than guessing. The saved frame belongs to the native window, not the tab or its title. The helper needs Accessibility access and does not request permissions itself.

## Opt-in local setup

Back up any existing Rex config, helper and helper source before replacing them. Compile `mac/recording.swift` with `swiftc -O` and run the compiled helper with `--test` before putting it at `~/.config/rex/recording`. Create `~/.config/rex/recording-state` privately if missing; do not clear an existing directory. In a configuration that **already** has these actions and bindings, updating the helper at the existing path is enough; no config reload is needed.

For a new setup, the following block can be added to `~/.config/rex/init.lua` after checking that the names and key bindings aren't already in use:

```lua
do
  local root = os.getenv('HOME') .. '/.config/rex/'
  local function preset(name, title, key, height)
    rex.action{name=name, title=title, repeats=false, run=function(ctx)
      local client, err = rex.call('client.inspect', {client_id=assert(ctx.client_id)})
      if not client then error(err, 0) end
      client = client.client
      if not client.info or client.info.kind ~= 'app' or client.principal.transport ~= 'unix' then
        error('Run this shortcut in the local Rex Mac app', 0)
      end
      local result, err = rex.exec({root .. 'recording', tostring(client.principal.pid),
                                   root .. 'recording-state', height})
      if not result then error(err, 0) end
      if not result.ok then error(result.stderr, 0) end
      return result.stdout
    end}
    rex.bind(key, name)
  end
  preset('demo_mode', 'Toggle Demo Mode (720p)', 'alt+cmd+1', '720')
  preset('recording_mode', 'Toggle Recording Mode (1080p)', 'alt+cmd+2', '1080')
end
```

Validate changed config with `rex --autostart=false config check`. Reload only when it is safe for connected clients; installing the helper doesn't require restarting the server.

## Full-width bottom pane

**Reported issue:** The following describes the intended behavior and an
older successful run. [Current support and retest plan](layout-contract.md).

Split a full-width terminal below, then split **the top region** left/right. The two upper columns may be single panes or vertical terminal stacks. For example: one upper-left pane, an upper-right two-pane stack, and one full-width bottom shell. Parfocal reflows visited upper stacks after a native resize. Rex scales all panes with the frame, including the bar. You can still drag the bar height or column widths; Parfocal doesn't write those dividers. Focusing the bar leaves the upper selections alone. Turning off Parfocal restores still-managed stack dividers without undoing a manual bar or column-width change.

## Verification

- `rex --autostart=false do tests/geometry.lua` checks planning and restoration; `rex --autostart=false do tests/bottom-bar.lua` simulates size and focus events and manual divider moves.
- `python3 -B tests/dividers.py` checks actual Rex divider resolution in disposable server sessions. It doesn't open a Mac window.
- `python3 -B tests/presets.py CLIENT --foreground-ok` is the live integration check. It focuses a disposable window and invokes the installed actions from the command palette on a display that fits both presets. It checks exact restore, terminal grids, Parfocal reflow, and manual bar and column divider changes. Run it only when a temporary focus change and test-only pointer input are safe.

Passed on Mac build 2275 / API 31. Each preset restored the original `(-2080, -295, 1600, 900)` frame, including after switching directly from Demo to Recording. The right stack expanded from 20/7 terminal rows at 720p to 37/7 at 1080p; the bottom bar changed from 121×4 to 196×8 columns×rows. Moving the bar to 28% and the left column to 57% triggered reflow. Disabling Parfocal restored the right stack's original split and kept both manual dividers. The original window and pre-existing saved frames were unchanged.

The live keymap separately resolved Option+Cmd+1 to `demo_mode` and Option+Cmd+2 to `recording_mode`. Synthetic keys did not reliably reach Rex's shortcut handler; the regression exercises the same installed actions via the palette, not physical keystrokes.
