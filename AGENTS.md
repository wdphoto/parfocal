# Working on Parfocal

Parfocal is an opt-in, per-tab vertical accordion for local Rex sessions on
macOS. Read the [README](README.md) and [layout contract](docs/layout-contract.md)
before changing behavior. Keep the core usable from a Git checkout without
an installer, compiled helper or login service.

## Code map

- `lua/action.lua` registers the two palette actions. `lua/platform/macos.lua`
  translates their requests into shell arguments. `lua/toggle.sh` owns
  startup, the inherited per-tab lock, stop requests and status probes.
- `lua/accordion.lua` starts the controller. `lua/parfocal/controller.lua`
  handles events, ownership, suspension and restoration. Keep Rex calls
  injectable so tests can supply a fake session.
- `lua/parfocal/geometry.lua` plans divider changes without calling Rex.
  Put sizing and timing defaults in `lua/parfocal/policy.lua`.
- `lua/parfocal/journal.lua` records confirmed ownership for crash recovery.
  See [operation and recovery](docs/toggle.md) before changing the protocol.
- `tests/fixture.lua` runs strict timed scenarios. See the [test reference](docs/controller-tests.md).
  `mac/`, `demo/` and `prototypes/` are not production dependencies.

## Invariants

1. Resize only vertical stacks of terminal panes. Never reorder, recreate
   or terminate a user's panes. Preserve column widths and structural bars.
2. Recheck the view, client, owner, focus, revision and divider before
   writing. An event alone is not proof that a write is safe. Never replay
   a stale plan. Rex API 31 has no conditional resize.
3. A user edit releases ownership. Never restore a split just because its
   ID survived. Match the binding, ordered topology and last confirmed
   ratio. A requested resize is not an acknowledgement.
4. Keep the lifetime guard inherited by the listener. Do not unlink an
   active guard or delete a pending recovery record to make a test pass.

## Validate changes

Use the installed Rex skill if available. Check [compatibility](docs/rex-compatibility.md)
and the running CLI/server before relying on beta APIs. Do not upgrade Rex,
reload config or change settings just to check support.

Run these checks from the repository root. They do not change live layouts:

```sh
rex --autostart=false do tests/geometry.lua
rex --autostart=false do tests/bottom-bar.lua
rex --autostart=false do tests/sharing.lua
sh -n lua/toggle.sh
python3 -B tests/locks.py
python3 -B tests/install.py
```

The last two require macOS. The install test clones **committed HEAD** by
default. Run `python3 -B tests/install.py --working-tree` to check pending
edits instead. Both modes use temporary configs and fake palette interaction.

Ask before changing live windows or configuration. With approval, run
[the relevant live tests](docs/validation.md) sequentially in disposable
sessions. Record the original session IDs. Verify fixture identity before
cleanup and confirm the original sessions remain afterward. If cleanup
fails, report it separately from the assertions. Never use a global close
shortcut. Shared-session validation needs a second independent app, not
another local copy with shared window restoration.

## Repository visibility and versioning

Keep the GitHub repository **private for all 0.0.x versions**. Only William
Duncan can decide when Parfocal is ready for **0.1.0**, the first public
release. Do not bump to 0.1.0, publish it or make the repository public
without his explicit go-ahead for that action. A milestone, merge, tag or
version number is never permission to publish.

## Review and release

- Branch from current `stage` as `feat/<topic>` or `fix/<topic>`. Open PRs
  into `stage`. Maintainers track tasks and human feedback in Kaiju;
  reference the task when available. Contributors need no private tooling.
- Explain the behavior change, tests run and anything still unverified.
  Request review, address feedback and record approval before signing
  off a task. Do not commit personal configs, terminal captures or local
  task data.
- Run the [daily-driver walkthrough](docs/daily-driver.md) on `stage`.
  Group notable changes under Unreleased in [CHANGELOG.md](CHANGELOG.md)
  using [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/).
  Prepare `VERSION` and the dated changelog entry on `stage` when ready.
  Do not create separate release notes.
- Release only via a PR from `stage` into `main`. After approval, merge
  without squashing, tag the merge commit `vX.Y.Z`, push the tag and
  fast-forward `stage` to `main`. Publishing or changing repository
  visibility requires explicit maintainer approval.
