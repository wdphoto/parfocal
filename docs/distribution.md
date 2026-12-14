# Distribution decision — 2026-12-12

**GitHub source only.** Use the [manual setup guide](install.md). An installer
is a Someday/Maybe idea, not a release requirement. [CHANGELOG.md](../CHANGELOG.md)
is the only release history; do not publish separate release notes.

Develop and test from this checkout. Keep Rex in
charge of loading configuration and Git in charge of source history. Don't
modify a personal config, fetch updates on startup, or install a login service.

## Current development workflow

- Run `rex --autostart=false do tests/geometry.lua` for the pure planner.
- `python3 -B tests/toggle.py CLIENT` stages a temporary module symlink and
  config and exercises a script-local action in a disposable Mac window.
  This is not an installed command-palette test. See [toggle notes](toggle.md)
  for the current module call and prerequisites.
- The staged link is **`parfocal` → this checkout's `lua/` directory**, not
  the repository root. The entry is `require('parfocal.action')(root, cli)`;
  both arguments are absolute paths. No `parfocal.setup()` exists today.
- For a future linked checkout, disable all managed tabs **before** changing
  files, especially the lifecycle wrapper. Review the Git diff, test, and
  validate the staged config. A fresh toggle starts a new Lua process and
  reads the new controller and geometry. A changed action or config entry
  also needs `rex config reload` on the server machine before re-enabling.
  Reloading config alone doesn't replace an existing detached runner. A
  symlink exposes uncommitted edits too; a commit is not an activation gate.

## Evidence and limits

**Official Rex docs.** [Splitting Configuration](https://www.superlogical.com/rex/docs/customize/config#splitting-configuration)
documents `require` for neighboring Lua files. [Execution Model](https://www.superlogical.com/rex/docs/customize/config#execution-model)
separates action registration from live callbacks. [Custom Actions](https://www.superlogical.com/rex/docs/customize/actions)
covers palette registration and reload; [Validation](https://www.superlogical.com/rex/docs/customize/config#validation)
allows checking another file without activating it. [exec.start](https://www.superlogical.com/rex/docs/reference/lua#rexexecstartargv-opts)
permits detached execution, not automatic process upgrades. No general Rex
Lua plugin installation/update command was found in the docs, installed CLI
help or Superlogical MCP changelog search for “plugin manager”. That finding
is scoped to the [checked versions](rex-compatibility.md), not a roadmap.

**Local probe.** With Rex 1.0.1, API 31, `rex --autostart=false config check`
on a temporary `init.lua` containing `require('parfocal')()` resolved a
sibling `parfocal/init.lua` returning a function that registered a dummy
action. Result: exit 0, one action. This makes a future directory entry point
plausible; it doesn't demonstrate automatic path discovery or an installed
Parfocal action. The probe files were removed.

**Superlogical community MCP and GitHub.** These are not official APIs:

- [Navigator discussion](https://discord.com/channels/1546797889009881158/1562101034103349341)
  (macOS, deferred): the author asked about cloning into the Rex config and
  using `require`. A reply mentioned plugin plans, not a release, date or
  endorsed distribution convention. Another developer shared a `package.path`
  approach. Their [vim-rex-navigator README](https://github.com/pankrashin/vim-rex-navigator/blob/54c07b13b47648a8767d5402897ca41c0f9902ed/README.md)
  (checked via `gh`) points Rex at an existing checkout's `rex/` directory.
  Its plugin manager examples refer to **Neovim**, not Rex.
- [Config hash report](https://discord.com/channels/1546797889009881158/1581156354687500439)
  (Linux, active bug): the reporter saw stale bindings after reload with
  `dofile`/`loadfile` or custom loaders. Not reproduced on our Mac. Prefer
  ordinary `require` and verify effective actions after any eventual reload.
- [Plugin API for custom UI](https://discord.com/channels/1546797889009881158/1575755924994265202)
  (macOS, deferred) concerns UI surfaces, not a package distribution API.

## Parked idea: reversible installer

Revisit only if manual setup or rollback is causing real problems and Rex
hasn't shipped a suitable mechanism. These are design notes, not commands.

1. **Development:** link the checkout's `lua/` as `parfocal` beside the
   effective `init.lua`. Respect `REX_CONFIG` and `XDG_CONFIG_HOME`, not just
   `~/.config/rex`. Show a proposed minimal config diff; never overwrite an
   existing module, unrelated config or user-managed symlink.
2. **Stable:** stage reviewed Git tags as immutable snapshots under
   `~/.local/share/parfocal/versions/<version>/`. Use a `current` symlink
   pointing at the selected module directory. Retain the last known-good one.
3. **Check/update:** verify CLI and server compatibility, test the candidate
   and validate a temporary merged config. Require explicit approval before
   changing live files or reloading. Stop managed tabs gracefully first;
   switch the link atomically and verify the action. No automatic downloads.
4. **Rollback/uninstall:** switch back to the previous verified snapshot or
   remove only installer-owned, unchanged entries. Preserve local edits, show
   conflicts and leave unrelated Rex files alone. Never assume a config reload
   itself stops a running controller.
