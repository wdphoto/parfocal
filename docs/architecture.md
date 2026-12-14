# Architecture and validation

## Current design: one Lua controller per enabled tab

The only supported deployment is one local Rex Mac app. The
[installation](install.md) links the checkout's `lua/` as `parfocal`
beside the config. The config and script have different module roots:

- **Config:** `require('parfocal.action')(root, cli, options)` registers
  Toggle and Status. Resolve the local session and focused tab at invocation,
  not config load. Check again after the Keep picker returns. No bindings
  by default; [rex.bind](https://www.superlogical.com/rex/docs/customize/keyboard-shortcuts)
  can bind these actions without Swift.
- **Mac launcher:** [macos.lua](../lua/platform/macos.lua) translates
  `toggle(tab, chrome)`, `status(tab)` and `keep(tab, token)` to separate
  arguments for [toggle.sh](../lua/toggle.sh). No interpolated command
  source. The wrapper owns Mac paths, private file creation, locking,
  process launch and stop notification. Only it needs to know where
  `~/Library/Caches` and `~/Library/Application Support` belong.
- **Script:** `rex do lua/accordion.lua` loads `parfocal.controller`
  relative to the script. One event loop handles a single session/window
  pair, with independent column preferences. Geometry and sizing policy
  take data, not OS commands. The controller revalidates before writing;
  API 31 still cannot make the final check and resize atomic.
- **Persistence:** the wrapper passes paths, not platform names. Lua
  publishes status and checkpoints confirmed divider ownership by replacing
  a sibling temporary file. This assumes same-filesystem replacement and
  private, writable directories. A recovery attempt is not a new enable.
  See the [full protocol](toggle.md) and [layout contract](layout-contract.md).

### Can we remove the wrapper?

Not safely on the [tested build](rex-compatibility.md). Keep the Lua
controller and the small Mac-specific launcher. Avoid a platform registry
or a second implementation until another target has passed a capability test.

| Alternative | Evidence and decision |
| --- | --- |
| Listen inside config | In an isolated `config check`, `rex.on` was a function but registering a handler warned that it **does nothing**. Timers were absent. An action cannot register it later. Use a [script event loop](https://www.superlogical.com/rex/docs/automate/lua-events). |
| Launch the script directly | [rex.exec.start](https://www.superlogical.com/rex/docs/reference/lua#rexexecstartargv-opts) with `detach=true` outlives the action. A child handle alone does not serialize separate actions after reload, prove identity or stop an orphan. No documented listener registry or cross-process mutex found. |
| Store PID or “running” state in Lua | Action-local state, PID reuse and check-then-create files cannot prove exclusive ownership. A temporary rename publishes a record; it does not lock it. `lockf` on FD 8 serializes probes/startup; the listener inherits FD 9 so killing just the wrapper does not allow a second writer. |
| Use a persistent supervisor or poll | Adds a service or idle work. Keep the stop marker and a read-only session view to wake the listener via client connection. Do not use a pane resize as a signal. |
| Replace all scripts or call a remote command | `client.set_script` replaces the client's scripts. [rex.exec.session](https://www.superlogical.com/rex/docs/reference/lua#rexexecsessionargv-opts) runs a command inside a new terminal on the session host. Neither is a scoped local listener handle. |

Reconsider only when we can demonstrate two concurrent starts, action reload,
wrapper death, listener death, stop during startup, and stale Keep after a new
generation, with no duplicate writer, lost manual edits or idle polling.
Keep the file digest and generation in the protocol until the replacement
can reject a picker referring to an older journal. Do not treat a lock
failure as contention unless it is the expected busy result.

### Community examples checked via GitHub, 2026-12-13

These are implementation examples, not Rex guarantees or dependencies.

- [golden-watch](https://github.com/megalithic/dotfiles/blob/f8ac6461fba551528cda3aef7533af919deb6f2b/config/rex/golden-watch.lua)
  splits a thin view-change listener from sizing logic. Its all-session
  launch agent is a poor fit for our opt-in tab lifetime.
- [rex-tabs](https://github.com/luongnv89/rex-extensions/blob/1b96a4df6f09261d2785d77cc6c26e463e4a6ba9/tabs/watcher.lua)
  tracks its own writes separately from human edits and polls a stop file
  once per second. Borrow the ownership distinction, not the polling.
- [clauth](https://github.com/uwuclxdy/clauth/blob/07d924459b9c8c44e03d56de75a0fde44da50205/rex-plugin/init.lua)
  separates optional watcher launch from its Lua module. Its
  [bootstrap](https://github.com/uwuclxdy/clauth/blob/07d924459b9c8c44e03d56de75a0fde44da50205/rex-plugin/start-watch.sh)
  checks PIDs and handles stale directory locks. Retain our inherited lock
  rather than age-based takeover.
- [tuist-rex](https://github.com/tuist/tuist/blob/e2caf706b1425549d0a98cd62574c437674da711/rex/lua/tuist-rex/init.lua)
  exposes a Lua setup entry point. A named setup table is worth considering
  if options grow; keep ordinary [require](https://www.superlogical.com/rex/docs/customize/config#splitting-configuration)
  and explicit absolute paths until app-side discovery is reliable.

## Deferred portability plan — not supported yet

[Rex installation](https://www.superlogical.com/rex/docs/installation)
lists Linux as server-only and the Windows client as an enrolled alpha.
[Where Lua runs](https://www.superlogical.com/rex/docs/reference/lua#where-lua-runs)
distinguishes actions on the local Mac/Windows client from a detached
script's **own** server connection. Never infer remote routing from the
action's session ID. Keep the remote rejection in place.

| Future experiment | Required proof before enabling |
| --- | --- |
| Mac → disposable Linux server | Route the script explicitly, scope locks and journals by host/account/session/tab, verify client identity and permissions. Disconnect and reconnect; never fall back to local. Try client-only installation first. |
| Windows → local | Verify Rex actions, event ordering and sizing first. Then test native argv, Unicode paths, storage, inherited exclusion or equivalent, replace semantics, crash recovery, DPI and shortcuts without WSL. |
| Windows → Linux | Repeat both sets of checks together; local success does not imply remote safety. |

For every combination require clean and customized installs, rollback,
uninstall, two independent columns, vertical stacks, fixed bottom bar,
manual overrides, zoom, tab changes, sharing, process death, guarded Keep,
exact restoration and disposable fixture cleanup. Compare unrelated session
IDs before and after. Record client, server, API and profile separately.
See [validation](validation.md). Swift window automation and demo recording
are optional Mac tools, not requirements for the controller.

## Historical experiments

The following notes describe earlier prototypes, not the current module
boundaries or a list of outstanding production tests.

## Phase 3 results — 2026-12-12, Mac 2275 / API 31

The two-terminal timed controller runs in `lua/accordion.lua`. The Python
suite (`tests/accordion.py`) checked steady switches, redundant focus, a
41-switch burst, zoom, manual divider changes, another active window,
restoration and fail-closed topology changes. In the normal run 63 events
led to 10 writes including initial sizing and restoration. No idle polling.

Separate temporary macOS AX/CoreGraphics automation targeted a disposable
Rex window. The client initially showed 50/50 despite a split request for
37%; explicitly set and verified 63/37 before the final trial. Alternated
10 clicks (16% and 91% window height) then 10 Command-Option-Up/Down inputs.
41 events, 22 writes: initial sizing, 20 alternating 80/20 changes, then
verified 63/37 restoration. Controller CPU time (`os.clock`, not wall time) per focus transition was 1.54–2.42 ms,
excluding the 12 ms coalescing timer, event delivery and rendering.

Not proven: interactive disable, abrupt exit restoration, concurrent CLI
writers, remote clients or TUI rendering. A second snapshot narrows but
cannot eliminate the final read/write race. Use only disposable sessions.

## Original design and gates

Start with a foreground, stoppable Rex Lua script scoped to one explicit
session and disposable window. No global bindings, polling or init.lua edits.
If a persistent script is unacceptable, revisit automatic mode before building it.

1. **Observe first, after approval.** In an isolated two-shell window record
   event count, revision, session context, active window, focused ID and view
   latency without logging terminal contents. Compare ten alternating clicks
   with ten native keyboard switches, repeated clicks on the same pane,
   manual drag, zoom, tab changes and rapid reversals. Record event order
   and callback delays. Compare raw counts against coalesced reads. Require
   correct final focus for both input paths, no cross-window attribution and
   acceptable latency. Stop if focus cannot be inferred reliably.
2. **Pure Lua planner.** Separate side-by-side columns, then accept only
   vertical trees of terminal leaves. Reject mixed subtrees. Give the selected
   leaf 0.8 and each other leaf 0.2/(n-1); singletons need no work. Postorder
   sum weights; each ratio is first child weight / total. Test both two-leaf
   selections, both three-leaf nestings, every focus position, larger trees,
   invalid shapes, independent columns and zero writes on a second pass.
3. **Separate approval for writes.** Initially two shells only. Guard session,
   active window, single-client ownership, unzoomed tiled state and stable
   split/leaf identities. Suspend on ambiguity, floats or topology changes.
   Save original ratios once, restore only on explicit disable with compatible
   topology and no conflicting manual edits.

Keep last observed snapshot revision per session, focus per window and selection
per column. Coalesce newer notifications into one pending refresh; ignore
revisions covered by a snapshot, not merely by a write response. Serialize
application, mark focus consumed before writing, and never reapply on unchanged
focus. This preserves manual drags and handles delayed self-events. Skip ratios
within tolerance. Revalidate before further writes; abandon stale plans.
No atomic revision precondition was found: a read/write race remains.
Suspend after repeated failures rather than retrying on every event.

Measure actual writes (at most one per changed divider), settling time and
idle event counts. Require no oscillation and reliable restoration before
testing TUIs for redraw, reflow, cursor and minimum useful rows. Defer
multi-column writes and adaptive sizing until those results are available.
