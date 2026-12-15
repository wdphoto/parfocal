# Persistent Parfocal on a local Mac

Use one local Rex Mac app and a local CLI/server. Tested on Mac build 2275,
CLI/server 1.0.1, API 31. No remote servers, login service, automatic updates
or startup toggle. This manual workflow needs no installer.

## Install or repair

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
   `~/Code/parfocal`, then `git -C ~/Code/parfocal checkout --detach REVISION`
   at a reviewed commit. For an existing checkout verify its origin, clean
   status and revision; don't reset, pull or reclone over it. Keep it available
   at login. Don't link a changing development branch.
3. With `config_file` set as above, run this check
   before editing. It reuses the exact link, creates it exclusively if absent,
   and refuses a directory, ordinary file or different symlink. Never use
   `ln -sf` or replace an unfamiliar path.

   ```sh
   python3 - "$config_file" "$HOME/Code/parfocal/lua" <<'PY'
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
   stop on ambiguous or duplicate entries. Preserve any reviewed options.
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

The repair was exercised on CLI/server 1.0.1 in a temporary config with a
nonstandard filename and a separate pinned checkout. The legacy loader failed;
the guarded draft kept the unrelated action and binding and exposed both
Parfocal actions. Backup restoration and a safe removal-only rollback both
passed. The live config was not changed or reloaded.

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
  Registration never starts a controller. See [operation](toggle.md).

## Update or uninstall

Toggle off in every managed tab while active, unzoomed, unshared and tiled.
Resolve pending recovery before changing code. Reloading does not stop a
runner. Never delete guards or recovery records to force an update.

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

`python3 -B tests/install.py --working-tree` exercises temporary configs and
private foreground servers, not the running app. Omit the flag to test HEAD.
