# Persistent Parfocal on a local Mac

Use one local Rex Mac app and a local CLI/server. No remote servers, login service, automatic updates
or startup toggle.

## Quick install and uninstall (macOS)

From a reviewed, pinned checkout (for example `~/Code/rex-mods/parfocal`), run:

```sh
sh install.sh install --dry-run   # show the config diff and link action
sh install.sh install             # ask before changing files
sh install.sh uninstall --dry-run
sh install.sh uninstall
```

The helper edits only the server's effective `init.lua` and the sibling
`parfocal` symlink. It validates a staged copy with the same `rex` binary,
checks the exact action inventory, effective key bindings and binding count
against the unrelated baseline, keeps a backup of any config it changes, and
rolls back on a failed check. To roll back an applied change, run the helper's
`uninstall` command or restore the `.before-parfocal.*` backup and remove the
linked module as in the manual guide. It never reloads config, starts or
reloads the account's server, creates a login service, downloads anything, or
touches running controllers or recovery records. To inspect the bindings Rex
actually registers, uninstall briefly runs a temporary private server with its
own socket and state directory; this does not open windows or contact the
account's running server. A `--dry-run` previews the text diff and link action
without loading the config; Rex validation and keymap checks run only after
confirmation (or `--yes`) and before any file is written. If install reuses an
existing correct module link, uninstall removes the config block but leaves
that user-owned link in place.

Validation runs your config with the same `rex` binary in `config check` and,
during validation and final verification, briefly in isolated private servers
with their own socket and state directory (never the account's server). Those
servers inherit `HOME` and run the config again. Top-level side effects in
`init.lua` and its `require`d modules therefore run more than once during
validation; `--dry-run` does not run them. Keep `init.lua` side-effect-free or
guard local actions.

Pass `--yes` to apply without prompting in a non-interactive shell. It uses
`rex` from `PATH` and this checkout's `lua/` directory by default; override
with `--rex`, `--source` or `--config`; `--dry-run` only previews. A
palette-only install adds no binding. Before updating or uninstalling, toggle Parfocal off in every
managed tab and resolve pending recovery; reloading config does not stop a
running listener. When ready, reload explicitly with
`rex --autostart=false config reload` and verify actions and keymap.

### Optional shortcut (example only)

Palette-only setup registers exactly `parfocal_toggle`,
`parfocal_toggle_column` and `parfocal_status` with no `parfocal_load_error`
and adds no binding. First verify those actions in `rex --autostart=false
actions`. If you want a direct key, add one user-owned line to `init.lua` (or
a `require`d user module) after the guarded block:

```lua
-- Optional example, not a universal recommendation; add after the actions load.
rex.bind("shift+cmd+f", "parfocal_toggle")
```

`shift+cmd+f` is only an example. Check `rex keymap` and the app's Settings →
Keyboard Shortcuts: app Settings overrides beat `init.lua`, and menu
equivalents may be invisible to `rex keymap`. Rex consumes a bound chord before
the focused terminal app, and a sequence steals its prefix. If the chord
conflicts or dispatch is unreliable, choose another chord or stay palette-only.
Keep key ownership in your config, outside the managed block. If you add this
binding, the quick helper preserves it on reinstall and refuses uninstall until
you remove the line yourself.

This supports one local macOS setup and needs Python 3 (already used by the
manual link check). Keep the [manual guide](#manual-install-or-repair), for repair,
rollback, or a detailed audit.

## Manual install or repair

1. Check `rex version`, `rex --autostart=false whoami --json` and
   `rex --autostart=false keymap`. Record the server's config path, bindings
   and `rex --autostart=false actions`. Use that exact file, not necessarily
   your shell's default: server `REX_CONFIG` is a filename, otherwise check
   `$XDG_CONFIG_HOME/rex/init.lua` or `$HOME/.config/rex/init.lua`.
   Set `config_file` to its absolute path. Create an empty file only if absent.
   Back up the file before editing
   (`backup=$(mktemp "$config_file.before-parfocal.XXXXXX") && cp -p "$config_file" "$backup"`).
   Stop on any error. Keep the backup and record the old link target.
2. Use a dedicated local checkout outside the config directory. For a new
   install, clone `https://github.com/wdphoto/parfocal.git` into **an absent**
   `~/Code/rex-mods/parfocal`, then `git -C ~/Code/rex-mods/parfocal checkout --detach REVISION`
   at a reviewed commit. For an existing checkout verify its origin, clean
   status and revision; don't reset, pull or reclone over it. Keep it available
   at login. Don't link a changing development branch.
3. With `config_file` set as above, run this check
   before editing. It reuses the exact link, creates it exclusively if absent,
   and refuses a directory, ordinary file or different symlink. Never use
   `ln -sf` or replace an unfamiliar path.

   ```sh
   python3 - "$config_file" "$HOME/Code/rex-mods/parfocal/lua" <<'PY'
   import os, sys
   from pathlib import Path
   config, root = map(Path, sys.argv[1:])
   link = config.parent / 'parfocal'
   if not config.is_absolute() or not config.is_file() or config.is_symlink():
       sys.exit('Check the actual config path first')
   if not root.is_absolute() or not all((root / f).is_file() for f in
           ('action.lua', 'platform/macos.lua', 'toggle.sh', 'accordion.lua')):
       sys.exit('Restore the pinned checkout first')
   try:
       link.symlink_to(root)
   except FileExistsError:
       if not link.is_symlink() or os.readlink(link) != str(root):
           sys.exit(f'Conflict: inspect {link} without replacing it')
   print(link)
   PY
   ```

4. In a draft copy of the config, search for `parfocal`, `action.lua` and
   existing imports. Keep exactly one block. If already identical, skip editing.
   Replace only the legacy Parfocal `dofile` or bare `require` registration;
   stop on ambiguous or duplicate entries. Preserve any reviewed options and
   any optional user-owned `rex.bind` line outside the block.
   Substitute the absolute link printed above and the absolute executable from
   `command -v rex` (prefer the stable Current path, not a numbered version).
   Keep the guard **in the config**, not inside the checkout it protects.

```lua
-- BEGIN Parfocal (palette only)
do
  local ok, err = pcall(function()
    require('parfocal.action')('/absolute/config/parfocal', '/absolute/bin/rex')
  end)
  if not ok then
    local reason = type(err) == 'string' and err or 'Lua registration failed'
    local message = 'Parfocal load failed: check the parfocal link and run rex config check. ' .. reason
    print(message)
    rex.action{
      name='parfocal_load_error', title='Parfocal: Load failed — check installation',
      category='Parfocal', description=message,
      run=function() error(message) end,
    }
  end
end
-- END Parfocal
```

## Repair a legacy install

If the server reports `module 'parfocal.platform.macos' not found` or the
Parfocal actions disappear after an update, check the actual server config
path from step 1. A healthy guarded install with all three actions needs no change.
Otherwise back up that config and record the old link target before proceeding.

The expected layout is `CONFIG_DIR/parfocal` → `PINNED_CHECKOUT/lua`, with
`platform/macos.lua` inside that link. Don't replace an unfamiliar link or
point it at the repository root. In a private draft, replace only the old
Parfocal `dofile(...)` or bare `require(...)` registration with the guarded
block above. Leave the rest of the config and all bindings intact. Have the
operator verify the draft and its action names before any approved apply.
If it fails, leave the live config alone. To undo an applied repair, use the
backup and the recorded link target as described under [Rollback](#update-or-uninstall);
don't reload a known-broken legacy block.

Rex supports [sibling modules](https://www.superlogical.com/rex/docs/customize/config#splitting-configuration).
An unguarded import can prevent later, unrelated actions from registering.
The guard catches ordinary Lua import and setup errors and registers a
visible diagnostic. It can't undo an action registered before a later error,
or catch invalid syntax in `init.lua` itself, Rex validation errors or
process failures. Treat any `parfocal_load_error` as a failed installation,
even if some Parfocal names are present.

## Verify before and after applying

- Stage the draft in a private temporary directory with the same sibling
  modules (including the link), or as a uniquely named draft beside the
  original. Run `rex --autostart=false config check PATH_TO_DRAFT`.
  Require success, **no `Parfocal load failed` message**, unchanged bindings
  and three Parfocal actions above the unrelated baseline. A caught failure
  deliberately passes Lua validation and registers a diagnostic instead.
- Review the diff against the backup. Only apply if the original still matches
  the backup. Run the same check on the actual path. With approval run
  `rex --autostart=false config reload` (account-wide), then
  `rex --autostart=false actions` and `rex --autostart=false keymap`.
  Verify `parfocal_toggle`, `parfocal_toggle_column`, `parfocal_status`, no `parfocal_load_error` and
  all previous unrelated names and keys. If unchanged and healthy, do nothing.
  Registration never starts a controller. See [usage](README.md#get-started).

## Update or uninstall

For the quick path, use `sh install.sh uninstall` as described above. Before
any update or uninstall, toggle off in every managed tab while active,
unzoomed, unshared and tiled. Resolve pending recovery before changing code.
Reloading does not stop a runner. Never delete guards or recovery records to
force an update. Mixed-version wrappers/listeners are not live-interoperable:
stop every managed tab before upgrading and switch all entry points together.

The manual update, rollback and removal steps remain:

- **Update:** verify the link and clean dedicated checkout, note `git rev-parse HEAD`,
  fetch and review the candidate. Skip if already pinned there. Test a separate
  detached checkout with a draft and sibling link first. Then switch the clean
  installed checkout with `git checkout --detach REVISION` and repeat verification.
  After Rex updates recheck app, CLI path/version and server/API separately.
- **Rollback:** return to the noted clean revision. Revert only your own edits
  using the backup and reviewed diff; recheck before reloading. If the previous
  entry was broken, stage removal instead of restoring a failing import.
- **Uninstall:** back up and remove only the reviewed block in a draft. Verify
  the unrelated baseline, apply, check and reload as above. Verify all Parfocal
  names are absent. Only unlink a symlink you created after `readlink` confirms
  its exact target. Leave the checkout, unrelated files and runtime data alone.
  Already absent means done. Stop on unexpected paths or local edits.

`python3 -B tests/install.py --working-tree` exercises the manual config path
with temporary configs and private foreground servers, not the running app.
Omit the flag to test HEAD. `python3 -B tests/installer.py` exercises the
quick helper in temporary configs; both it and the manual install test run as
part of `sh tests/check.sh`.
