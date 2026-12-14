# Try Parfocal on a local Mac

Private preview. You need repo access, a local Rex Mac app, one app client
and the matching CLI. Tested on Mac build 2275, CLI/server 1.0.1, API 31.
Do not use remote servers or Windows. The Swift helper and its permissions
are optional and separate.

## Install

1. With Rex open, check `rex version` and `rex --autostart=false whoami --json`.
   Confirm the local endpoint and tested API. Identify the **exact file**
   used by the running server and back it up. An explicit `REX_CONFIG` is
   a file (not necessarily named init.lua); otherwise the usual path is
   `$XDG_CONFIG_HOME/rex/init.lua` or `$HOME/.config/rex/init.lua`.
   The server's environment can differ from your shell's.
2. Substitute that absolute filename and the maintainer's reviewed commit
   below. Use a new checkout outside the config directory. Continue only
   if the entire subshell succeeds and prints both paths.

   ```sh
   config_file='/absolute/path/to/the/actual/config.lua'
   revision='REPLACE_WITH_REVIEWED_COMMIT'
   (
     set -eu
     test -f "$config_file"
     config_dir=$(dirname "$config_file")
     module="$config_dir/parfocal"
     test ! -e "$module"
     test ! -L "$module"
     repo="$HOME/Code/parfocal"
     cli=$(command -v rex)
     case "$cli" in /*) ;; *) exit 1 ;; esac
     git clone https://github.com/wdphoto/parfocal.git "$repo"
     git -C "$repo" checkout --detach "$revision"
     test -f "$repo/lua/action.lua"
     ln -s "$repo/lua" "$module"
     printf '%s\n' "$module" "$cli"
   )
   ```

3. Append this to `$config_file`, substituting the two **absolute**
   paths printed above. No shell expansion happens inside Lua.

   ```lua
   require('parfocal.action')(
     '/absolute/path/to/rex/parfocal',
     '/absolute/path/to/rex'
   )
   ```

4. Run `rex --autostart=false config check "$config_file"`. Check the
   reported actions and resolve errors before proceeding. When ready,
   run `rex --autostart=false config reload`. This affects the entire
   account. Try **Parfocal: Toggle Accordion** in a disposable tab with two
   vertically stacked terminals. Switch focus and toggle off to restore.
   See [operation and limitations](toggle.md).

## Update or uninstall

Toggle off in every managed tab while active, unzoomed, unshared and tiled.
Resolve any pending recovery before changing versions. A reload alone will
not stop old processes. Note the old Git revision for rollback.

- **Update:** fetch and check out the reviewed revision. Repeat config
  check and reload. Revert to the noted revision if needed.
- **Uninstall:** remove just the snippet, check the config and reload. Verify
  the module path is the symlink you created before unlinking it. Remove
  the checkout only if you no longer need it. Do not remove runtime files
  while a controller may still hold a guard.

## Why explicit paths?

This preserves sibling `require` imports without a custom loader.
In the local CLI config check, `debug.getinfo(1,"S").source` returned an
absolute path without an @ prefix. In a CLI script, `rex.exec` found Rex on
PATH. Neither proves the bundled app environment. No automatic path
detection, license change or publication is assumed. The
[community example](https://github.com/paul-enz/vim-rex-navigator/tree/af0a8ab72e25161064b7296ee430b8a66d35f68c)
is a convention, not a package manager. Run `python3 tests/install.py`
to check a temporary local clone and removal without a reload.
