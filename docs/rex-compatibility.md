# Rex compatibility — 2026-12-15

**Review reconciliation, 2026-12-15.** Before development, local and GitHub [main `7d73bd6`](https://github.com/wdphoto/parfocal/commit/7d73bd6080dd840dc6dc01e2ce8e51be7464457c)
matched via `gh`; the community smart-splits and rex-durable pins below are
unchanged. Running Mac 1.0.0 (2275), configured/PATH CLI 1.0.1 (`fd6318a2`),
connected server 1.0.1/API 31. The separate bundled CLI previously reported
1.0.1; its fresh `version` probe timed out. Installed skill, Toggle and Status
registration, live schemas and official [view](https://www.superlogical.com/rex/docs/reference/api#sessionview)
and [resize](https://www.superlogical.com/rex/docs/reference/api#sessionresizepane)
docs rechecked: no conditional divider write. Latest [MCP changelogs](https://www.superlogical.com/rex/changelog):
Mac 1.0.1-preview.3 (2420, `24877eb3d2b92df280aafc35081d9f18bab8b506`),
Server & CLI 1.0.2-preview.3 (`b74a3a36ea94fa14b30a6891bec2f6f7016a647d`).
Neither announces an accordion or conditional resize; the [accordion request](https://discord.com/channels/1546797889009881158/1572745972956790894)
remains active. Preview window behavior was not tested. No live layout or config changes during reconciliation.

**Session recheck, 2026-12-15 UTC.** Running Mac app 1.0.0 build 2275
(confirmed against the running PID); bundled and PATH/project CLI 1.0.1
(`fd6318a2`); connected server 1.0.1/API 31. Installed skill and live
registration checked: Toggle and Status are both present; neither invoked.
The live schema and [official resize reference](https://www.superlogical.com/rex/docs/reference/api#sessionresizepane)
still have no conditional resize. The [sibling module docs](https://www.superlogical.com/rex/docs/customize/config#splitting-configuration)
still match the install guide. Via `gh`: public [main `5b6621f`](https://github.com/wdphoto/parfocal/commit/5b6621f81aba463cfec6ce4a437224769c50faaf),
no `stage` branch, community `smart-splits` and `rex-durable` pins below
unchanged. Superlogical MCP latest Mac 1.0.1-preview.2 build 2338
(`696d1a33`) and Server & CLI 1.0.2-preview.3 (`b74a3a36`) are unchanged.
The [accordion request](https://discord.com/channels/1546797889009881158/1572745972956790894)
is still active; the Parfocal demo linked there is not a native Rex release.
No live layout, config, or server changes during preflight. A later approved
[Status/Keep smoke test](validation.md#installed-status-picker--2026-12-15-utc)
passed in a disposable session. Independent second-client behavior was not
retested.

## Supported setup and update sign-off

Parfocal supports one local Mac app connected to its local server. The
verified tuple is Mac 1.0.0 build 2275, bundled CLI 1.0.1 and the selected
project CLI 1.0.1 (both `fd6318a2`), connected server 1.0.1/API 31. The live
palette check used a dedicated, detached Parfocal checkout at
[`943e68e`](https://github.com/wdphoto/parfocal/commit/943e68e).
These are tested versions, not a promise that newer or remote combinations work.

1. **Preflight:** Record the running app build, bundled CLI version, actual
   project CLI path/version, connected server version/API, and both the old
   and proposed Parfocal revisions. Check the live action names and bindings
   as the baseline. Recheck the resize schema and upstream changes; don't
   relax the controller's guards to get a new build working.
2. **Stage:** Use a separate pinned checkout and [a draft config](install.md#verify-before-and-after-applying).
   Require both Parfocal actions, the unrelated actions and bindings, and no
   `parfocal_load_error`. Run the offline checks and private cold-start test.
   A guarded import can pass `config check` while still being broken.
3. **Apply only with approval:** Toggle off every managed tab and resolve
   pending recovery while the old build is still installed. Keep the old
   revision, config backup and link target. Never clear a lock or journal
   to force an update. After the approved apply, compare the action and
   binding inventory and run [disposable live checks](validation.md) with
   separate approval. Verify cleanup and the original session inventory.
4. **Go/no-go:** A human reviews the results and the daily-driver walkthrough
   before signing off. Missing actions, unexpected binding changes, unsafe
   restoration or failed cleanup mean stop. [Roll back](install.md#update-or-uninstall)
   to the verified prior revision and reviewed config; don't reload a known
   broken entry. Record untested scenarios as unverified, not passes. No
   automatic upgrade, restart or release is implied by these checks.

## Previous checks

**Distribution preflight, 2026-12-15.** Running Mac build 2275;
bundled and PATH CLI 1.0.1 (`fd6318a2`); connected server 1.0.1/API 31.
Checked the installed skill and live actions: Toggle and Status are both
registered. No conditional resize in `session.resize_pane`. Official
[sibling module documentation](https://www.superlogical.com/rex/docs/customize/config#splitting-configuration)
still matches the install guide. Via `gh`: [main and stage at
`a78ad1f`](https://github.com/wdphoto/parfocal/commit/a78ad1f44aa932510c153f80c2eefba10e5eeb6e);
community pins below rechecked. Superlogical MCP latest Mac build 2338
(`696d1a33`) and Server & CLI preview.3 (`b74a3a36`) unchanged; the
[accordion request](https://discord.com/channels/1546797889009881158/1572745972956790894)
is still active. No live layout, config, or server changes. Independent
second-client behavior was not retested.

**Resolved — protected registration, 2026-12-14.** Reproduced the legacy
`dofile` failure in isolation (missing `parfocal.platform.macos`, zero actions).
The [documented sibling module mechanism](https://www.superlogical.com/rex/docs/customize/config#splitting-configuration)
plus a config-local `pcall` passed private server cold starts on CLI/server
1.0.1: 11 actions healthy; all nine unrelated actions plus a diagnostic with
the link absent. Live config check and reload: 11 actions, seven unchanged
bindings. No live restart, OS reboot or future Rex build tested. Verify
names after reload, not just the [validation exit code](https://www.superlogical.com/rex/docs/customize/config#validation).

Earlier loading recheck: running Mac 2275, bundled and PATH CLI 1.0.1
(`fd6318a2`), connected server 1.0.1/API 31. Installed skill checked.
**No Parfocal entry in the server `rex actions` list** this time; cause
unverified. Live `server.config_reload` exists; not invoked. The
[reload contract](https://www.superlogical.com/rex/docs/reference/api#serverconfig_reload)
covers `require`, already used by the [install guide](install.md).
[Config hash report](https://discord.com/channels/1546797889009881158/1581156354687500439)
is active, Linux, about `dofile`/`loadfile`, not proof of this Mac failure.
Via gh: [stage 49b6d0c](https://github.com/wdphoto/parfocal/commit/49b6d0c1508c3d1849a456e8d15bbed83599210a),
community pins below unchanged. MCP latest Mac 2338 (`696d1a33`) and
Server & CLI preview.3 (`b74a3a36`) unchanged.

#37 recheck: running Mac build 2275, bundled and PATH CLI 1.0.1
(`fd6318a2`), connected server 1.0.1/API 31. Installed skill and live
actions checked: Toggle only; no reload. No conditional resize in
`api describe session.resize_pane` or the [Mac resize action](https://www.superlogical.com/rex/docs/reference/mac-actions#action-pane-resize).
GitHub via gh: [stage 84a5966](https://github.com/wdphoto/parfocal/commit/84a5966c3acea8fa2fa94e7b4ffc2d032b7bf02e);
both community pins below unchanged. Superlogical MCP latest Mac 2338
(`696d1a33`), Server & CLI preview.3 (`b74a3a36`), accordion request
still active. Live frame reflow not retested.

## Controller portability — 2026-12-13

Running Mac build 2275 (client 1.0.0); bundled and PATH CLI 1.0.1
(`fd6318a2`); local connected server 1.0.1, API 31. Installed skill and
live action list checked: Toggle and both window presets, **not** Status.
No config reload. No conditional resize or listener lock/stop method in
the live API. `client.set_script` replaces a client's scripts; not a
per-tab listener registry. A read-only `rex do` probe found Lua 5.1,
events, timers and exec, no top-level rex.lock, rex.ipc or rex.storage.
See [architecture and pinned community code](architecture.md).

Via gh: private [stage 84a5966](https://github.com/wdphoto/parfocal/commit/84a5966c3acea8fa2fa94e7b4ffc2d032b7bf02e).
Superlogical MCP: latest Mac 1.0.1-preview.2 build 2338 (`696d1a33`),
Server & CLI 1.0.2-preview.3 (`b74a3a36`), no relevant change.
[Config event hooks](https://discord.com/channels/1546797889009881158/1580195707107803197),
[plugins](https://discord.com/channels/1546797889009881158/1568529376382029904)
and [accordion](https://discord.com/channels/1546797889009881158/1572745972956790894)
remain active requests, not releases. [Execution contexts](https://www.superlogical.com/rex/docs/reference/lua#where-each-function-works)
still separate script events from config UI. Windows and Linux not tested.

## Earlier checks

Status and recovery recheck (2026-12-13): running Mac build 2275, bundled and PATH CLI
1.0.1 (`fd6318a2`), connected server 1.0.1/API 31. Rechecked the installed
skill, actions and resize schema (no conditional or batch write). Via gh:
[stage dff6d5a8](https://github.com/wdphoto/parfocal/commit/dff6d5a8de92ab018a182286c2b05a5379b28153);
community examples [smart-splits 13950be0](https://github.com/rawnly/smart-splits-backend-rex/tree/13950be0566162a54d8e5225dadf6de2399e2ea4)
and [durable 0300f09d](https://github.com/fazxes/rex-durable/tree/0300f09d455e1bc398419acfa9057af2464cbe24).
Superlogical MCP latest Mac 2338 (`696d1a33`), Server & CLI 1.0.2-preview.3
(`b74a3a36`), [accordion request](https://discord.com/channels/1546797889009881158/1572745972956790894)
still active. [Picker docs](https://www.superlogical.com/rex/docs/reference/lua#rexuipick123--125)
support a status row; local config check accepts both actions with string
keywords. Palette display and live recovery unverified.

Audit item review (2026-12-13, read-only): no change to the running Mac build
(2275, connected client 1.0.0), bundled/PATH CLI (1.0.1, `fd6318a2`), or
connected server (1.0.1 / API 31). Rechecked the installed skill, registered
actions, session layout and `session.resize_pane`: still no conditional or
batch resize. The [CLI capture docs](https://www.superlogical.com/rex/docs/reference/cli#rex-capture)
match the read-only capture of `parfocal-guest`. [Action error reporting](https://www.superlogical.com/rex/docs/customize/actions#errors)
is documented; successful palette result display remains unverified. Via `gh`,
[stage `dff6d5a8`](https://github.com/wdphoto/parfocal/commit/dff6d5a8de92ab018a182286c2b05a5379b28153),
main `a8aaa024`, and the community pins `13950be0` and `af0a8ab7` were unchanged.
MCP latest remains Mac 2338 (`696d1a33`) and Server & CLI 1.0.2-preview.3
(`b74a3a36`); [accordion feedback](https://discord.com/channels/1546797889009881158/1572745972956790894)
and [modified-click feedback](https://discord.com/channels/1546797889009881158/1569342966730854471)
are active, not fixes. Physical Shift-click was reported, not reproduced.
No live window, config or server changes.

Audit recheck (2026-12-13, read-only): running Mac app from `/Applications/Rex.app` reports bundle 2275 and client version 1.0.0 via `client ls`. Bundled/PATH CLI 1.0.1 (`fd6318a2`), connected server 1.0.1 / API 31. Live `actions` lists `parfocal_toggle`, `demo_mode`, `recording_mode`. `api describe session.resize_pane` still has no revision or ratio precondition, and `api list` has no batch layout/ratio method. MCP latest is unchanged: Mac 1.0.1-preview.2 (2338), Server & CLI 1.0.2-preview.3. Docs list no plugin/package manager. [Where Each Function Works](https://www.superlogical.com/rex/docs/reference/lua#where-each-function-works) confirms `rex.on`/`rex.after` work only in scripts, not config, and `rex.ui.*` only inside actions. Events reference lists `block_owner_changed`, `client_connection_changed` and `active_window_changed`, which Parfocal doesn't use yet. Feedback statuses: accordion 1572745972956790894 active, plugins 1561995115671588904 deferred, config-hash 1581156354687500439 active. `gh`: Parfocal main `a8aaa024`, stage `dff6d5a8`. Community pins: smart-splits `13950be0`, pankrashin/vim-rex-navigator `54c07b13` (both unchanged), paul-enz/vim-rex-navigator `af0a8ab7` (install convention: clone into the config dir, use `pcall(require)` and `setup()`). No live windows, config or server touched.

Status recheck (2026-12-13): `gh` confirms [Parfocal main](https://github.com/wdphoto/parfocal/commit/a8aaa0248bef86e0d168f20ea2fa2675ddad1e27) at v0.0.5. No change to the running build, CLI/server versions, latest MCP releases, community example or action context below. Live actions list the toggle and both presets; no UI tests rerun.

## Mac resize shortcuts — 2026-12-13

Rechecked the installed skill, running Mac build 2275 (PID via `lsappinfo`),
bundled and PATH CLI 1.0.1 (`fd6318a2`), and connected server 1.0.1 / API 31.
Live `actions`, `keymap`, and `api describe client.action` confirm both
resize actions and `alt+cmd+1` / `alt+cmd+2` bindings. The [actions](https://www.superlogical.com/rex/docs/customize/actions#the-run-function)
context identifies the initiating client, not its native window; [native window
context](https://discord.com/channels/1546797889009881158/1577901051254804610)
is an active request, not shipped. Latest MCP Mac build 2338 (`696d1a33`) and
Server & CLI 1.0.2-preview.3 (`b74a3a36`) unchanged; neither is running here.
`gh` verified Parfocal upstream `a704595c9d0be91775cb18397b278a5e1d789be7`
and the [community smart-splits example](https://github.com/rawnly/smart-splits-backend-rex/blob/13950be0566162a54d8e5225dadf6de2399e2ea4/lua/smart-splits-backend-rex/resize.lua)
at the same pinned SHA; it concerns pane sizes, not native window frames.

Both shortcuts reached the installed helper but it rejected an ordinary,
non-full-screen Rex window with missing `AXIdentifier` before changing its
frame. A read-only probe through Rex `exec` confirmed the focused AX window
matched a WindowServer window by PID, bounds, and title. The fix is in the
local resize helper, not Parfocal. With approval, both installed palette
actions passed their native-frame round trips and cross-preset restore in a
disposable Mac window with Parfocal active. See [measured frames and pane
sizes](resize-presets.md#verification). The keymap was checked separately;
synthetic keystrokes were not reliable. No config reload or server restart.

## Preference storage check — 2026-12-13

Rechecked build 2275, bundled/PATH CLI 1.0.1 fd6318a2, server 1.0.1 API 31,
installed skill, registered toggle, API list, smart-splits HEAD and MCP latest
Mac/server releases: unchanged. An isolated `config check` with
`rex.set("parfocal.enabled", true)` reported zero settings and a warning that
the line has no effect. [Settings](https://www.superlogical.com/rex/docs/customize/config#settings)
are load-time only. No general extension store found. [Mac metadata](https://discord.com/channels/1546797889009881158/1567398197318389813)
is deferred; [server metadata](https://discord.com/channels/1546797889009881158/1575169151876735006)
is an active request, not a release. [Session restore](https://www.superlogical.com/rex/docs/features/session-restore)
is distinct from extension state; ID stability across server restarts unverified.

Live `rex do --all` supports cross-session [events](https://www.superlogical.com/rex/docs/automate/lua-events);
terminal.pwd is last reported, not necessarily the current process directory.
Ollama search and `gh` confirmed community JSON-file examples:
[muuvmuuv](https://gist.github.com/muuvmuuv/6c3c5ec759a9734a0466287f97296d35/c21a2f155ce5188ab49657999cbe6f7363eebca2)
and [rex-durable](https://github.com/fazxes/rex-durable/blob/0300f09d455e1bc398419acfa9057af2464cbe24/durable.lua).
No startup behavior tested or changed.

## Baseline

Milestone review: rechecked running build, both CLIs, connected server, installed skill, server actions/API list and pinned community HEAD below; no change. MCP latest: Mac 2338 (696d1a33), Server & CLI 1.0.2-preview.3 (b74a3a36), not the running versions. [Resize Pane](https://www.superlogical.com/rex/docs/reference/mac-actions#action-pane-resize) is a relative command, not evidence of a resize notification. [Split reset](https://discord.com/channels/1546797889009881158/1567928662911750145) marked completed; pane snapping request 1566806437689299084 active. Neither verifies Parfocal reflow.

Live follow-up: the installed terminal block advertises `size_changed` via
`session.describe_block`. [Terminal events](https://www.superlogical.com/rex/docs/reference/events#terminal-events)
use the Lua name `terminal.size_changed`. A native frame change affected rows
without advancing the session revision. Verified event-driven reflow and the
temporary palette action on build 2275. See [validation](validation.md).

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
