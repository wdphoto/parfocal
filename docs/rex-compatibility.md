# Rex compatibility — 2026-12-12

No version change from the handoff. Running Mac build **2275** independently
confirmed by lsappinfo against the Rex PID; installed CFBundleVersion also 2275.
Bundled CLI and PATH CLI (RexServer/Versions/Current) each reported 1.0.1,
fd6318a2a8b1aeb29f554dc25d55aaaa8febbdb0, API 31 via version.
Connected server: 1.0.1, revision 31 via rex --autostart=false whoami --json.

## Toggle recheck — 2026-12-12

No change to running Mac, bundled and PATH CLI, connected server, latest
Mac/server MCP releases or community HEAD (`gh api`, SHA below). Rechecked
installed skill, actions and API list. [Custom actions](https://www.superlogical.com/rex/docs/customize/actions)
can appear in the palette; [exec.start](https://www.superlogical.com/rex/docs/reference/lua#rexexecstartargv-opts)
supports detach. Installed CLI exposes `--action` for script-local testing.
No built-in Parfocal action. [Cross-server config feedback](https://discord.com/channels/1546797889009881158/1563540693979234386)
is an active request, not shipped behavior. No live config reload or palette verification.

## Module distribution recheck — 2026-12-12

Same baseline. A temporary `config check` resolved `parfocal/init.lua` via
`require('parfocal')` and reported one test action. No general Lua plugin
manager found. [Distribution research](distribution.md) records official
sources, feedback statuses and the pinned community navigator example.

## Motion recheck — 2026-12-12

No change: running Mac 2275, bundled/PATH CLI and server versions above,
MCP latest Mac and Server & CLI releases and community smart-splits HEAD
unchanged. Checked installed skill, `-C CLIENT actions`, `api describe
session.resize_pane`, official docs, MCP, GitHub via gh and Exa. Native
animation and reflow settings exist, but the divider API still has no easing
or duration argument. See [motion and stack tests](motion.md).

## Installed evidence

Checked the installed skill, actions, API list and live api describe for
session.view and session.resize_pane with autostart disabled. No accordion
found in those surfaces. A one-shot read-only rex do probe confirmed
rex.session.view{} returned a table with numeric revision and string
windows[1].focused_block_id, nil error. A temporary script loaded a sibling
Lua file via require from outside its directory. Nested package distribution
and config loading not tested.

rex.session.resize_pane, rex.on and rex.after were functions. Schema and
[Lua binding](https://www.superlogical.com/rex/docs/reference/lua#rexsessionmethodargs)
give this call shape (tested on disposable panes at 0.65 and 0.5):

    local result, err = rex.session.resize_pane{
      session_id = sid, direction = "vertical",
      before_block_id = top, after_block_id = bottom, ratio = 0.8
    }

Success returns a revision field; API failure returns nil and a message.
Lua fills omitted session_id from context. The innermost matching split
wins; leaves need not touch. Ratio is the before share, strictly between
0 and 1. Focus stays put, even inactive windows are writable, and the schema claims every
call advances revision and emits session_view_changed. **Live exception:**
repeating 0.65 returned the same revision (4 → 4) and no event. Do not
rely on suppression or on receipt of a notification to release a guard.
The event carries revision rather than a snapshot; delivery can be out of order.

## Published evidence

- Official [events](https://www.superlogical.com/rex/docs/automate/lua-events),
  [scripts](https://www.superlogical.com/rex/docs/automate/lua-scripts)
  and [event reference](https://www.superlogical.com/rex/docs/reference/events#session-events)
  checked via Superlogical MCP. Config receives no events. Use rex do with
  rex.on; handlers can delay other callbacks. rex.after returns a cancellable
  timer; pass ctx.session_id explicitly because timer defaults differ.
- Latest MCP changelogs: Mac 1.0.1-preview.2 build 2338
  (696d1a33e78fdc528b8535f276880e1425f27405), Server & CLI 1.0.2-preview.3
  (b74a3a36ea94fa14b30a6891bec2f6f7016a647d). Neither announces an accordion
  or dedicated pane-focus event. Not the local baseline.
- Discord via MCP: [accordion](https://discord.com/channels/1546797889009881158/1572745972956790894)
  and [visibility](https://discord.com/channels/1546797889009881158/1565041885108633651)
  are active requests. A participant reports same-tab pane switches emit
  session_view_changed. [Zoom resize ordering](https://discord.com/channels/1546797889009881158/1565335775657328690)
  is an active bug report, not proof of an accordion defect.
- Community only: [smart-splits backend](https://github.com/rawnly/smart-splits-backend-rex/blob/13950be0566162a54d8e5225dadf6de2399e2ea4/lua/smart-splits-backend-rex/resize.lua)
  inspected via gh. Delegates directional resizing to a wrapper; not evidence
  for automatic focus detection or a dependency.
