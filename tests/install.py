"""Exercise the documented link check and protected config in isolation."""
import argparse
import json
import shutil
import subprocess as sp
import sys
import tempfile
import textwrap
from pathlib import Path

from cold_start import cold_actions, cold_inventory


def check(path, count, diagnostic=''):
    result = sp.run([cli, '--autostart=false', 'config', 'check', str(path)],
                    text=True, check=True, capture_output=True)
    output = result.stdout + result.stderr
    assert f'actions: {count}' in output.splitlines(), output
    assert ('Parfocal load failed:' in output) == bool(diagnostic), output
    assert diagnostic in output, output


def check_rejected(path, diagnostic):
    result = sp.run([cli, '--autostart=false', 'config', 'check', str(path)],
                    text=True, capture_output=True)
    output = result.stdout + result.stderr
    assert result.returncode == 1 and diagnostic in output, (result.returncode, output)


def link(root, conflict=False):
    result = sp.run([sys.executable, '-B', '-', str(init), str(root)],
                    input=link_check, text=True, capture_output=True)
    assert result.returncode == int(conflict), result.stderr
    if conflict:
        assert 'Conflict:' in result.stderr


parser = argparse.ArgumentParser()
parser.add_argument('--working-tree', action='store_true', help='test uncommitted source instead of HEAD')
args = parser.parse_args()
source = Path(__file__).resolve().parents[1]
cli = shutil.which('rex')
assert cli and Path(cli).is_absolute()
with tempfile.TemporaryDirectory(prefix='pf install ') as tmp:
    base = Path(tmp)
    repo = source if args.working_tree else base/'checkout'
    if not args.working_tree:
        sp.run(['git', 'clone', '-q', '--local', str(source), str(repo)], check=True)
    init = base/'custom account.lua'
    module = base/'parfocal'
    guide = (repo/'INSTALL.md').read_text()
    link_check = textwrap.dedent(guide.split("<<'PY'\n")[1].split('\n   PY')[0])
    snippet = next(block.split('```')[0] for block in guide.split('```lua\n')[1:]
                   if 'BEGIN Parfocal' in block)
    snippet = snippet.replace("'/absolute/config/parfocal'", json.dumps(str(module)))
    snippet = snippet.replace("'/absolute/bin/rex'", json.dumps(cli))
    unrelated = ('rex.action{name="existing", title="Existing", run=function() end}\n'
                 'rex.bind("alt+cmd+9", "existing")\n')
    healthy = {'parfocal_toggle', 'parfocal_toggle_column', 'parfocal_status'}
    unrelated_bindings = {(('alt+cmd+9',), 'existing')}
    optional = next((line.strip() for line in guide.splitlines()
                     if line.strip().startswith('rex.bind(') and 'parfocal_toggle' in line), None)
    optional_binding = {(('shift+cmd+f',), 'parfocal_toggle')}
    init.write_text('')
    for conflict in ('file', 'directory', 'dangling'):
        if conflict == 'file':
            module.write_text('mine')
        elif conflict == 'directory':
            module.mkdir()
        else:
            module.symlink_to(base/'missing')
        inode = module.lstat().st_ino
        link(repo/'lua', conflict=True)
        assert module.lstat().st_ino == inode
        module.rmdir() if module.is_dir() else module.unlink()

    for original in ('', unrelated):
        init.write_text(original)
        count = int(bool(original))
        check(init, count)
        baseline_bindings = unrelated_bindings if original else set()
        assert cold_inventory(cli, init) == ({'existing'} if original else set(), baseline_bindings)
        link(repo/'lua')
        init.write_text(snippet + original)
        link(repo/'lua')  # exact existing link: no second registration
        assert init.read_text() == snippet + original
        check(init, count + len(healthy))
        assert cold_actions(cli, init) == healthy | ({'existing'} if original else set())
        assert cold_inventory(cli, init) == (
            healthy | ({'existing'} if original else set()), baseline_bindings)
        if original and optional:
            # The documented optional binding is user-owned and added only
            # after the three actions register, with no other key changes.
            installed = init.read_text()
            init.write_text(installed + optional + '\n')
            check(init, len(healthy) + 1)
            assert cold_inventory(cli, init) == (
                healthy | {'existing'}, baseline_bindings | optional_binding)
            init.write_text(installed)
            assert cold_inventory(cli, init) == (
                healthy | {'existing'}, baseline_bindings)
        if original:
            module.unlink()
            # The unrelated action is deliberately registered AFTER Parfocal.
            fallback = {'parfocal_load_error', 'existing'}
            check(init, 2, 'parfocal.action')
            assert cold_actions(cli, init) == fallback
            candidate = base/'upgrade'
            shutil.copytree(repo/'lua', candidate)
            link(candidate)
            adapter = candidate/'platform/macos.lua'
            adapter.unlink()
            plain = base/'unguarded account.lua'
            plain.write_text(f'require("parfocal.action")({json.dumps(str(module))}, {json.dumps(cli)})\n' + original)
            check_rejected(plain, 'parfocal.platform.macos')
            assert cold_actions(cli, plain) == set(), 'unguarded failure must be distinguishable'
            check(init, 2, 'parfocal.platform.macos')
            assert cold_actions(cli, init) == fallback
            print('PASS: missing Mac adapter rejects bare require; guarded config keeps sentinel and diagnostic')

            shutil.copyfile(repo/'lua/platform/macos.lua', adapter)
            for path in (plain, init):
                check(path, len(healthy) + 1)
                assert cold_actions(cli, path) == healthy | {'existing'}
            print('PASS: restoring the pinned adapter returns both toggles, Status and the sentinel')

            partial = ('return function()\n'
                       '  rex.action{name="parfocal_toggle", title="Partial", run=function() end}\n'
                       '  error("partial registration")\nend')
            for code, reason, names in [
                ('not valid lua !!!', 'action.lua', fallback),
                ('return function() error("broken setup") end', 'broken setup', fallback),
                (partial, 'partial registration', fallback | {'parfocal_toggle'}),
            ]:
                (candidate/'action.lua').write_text(code)
                check(init, len(names), reason)
                assert cold_actions(cli, init) == names
            print('PASS: guarded setup failures stay visible, even after a partial registration')
            module.unlink()
            link(repo/'lua')
            check(init, len(healthy) + 1)
            assert cold_actions(cli, init) == healthy | {'existing'}
        installed = init.read_text()
        assert installed.startswith(snippet)
        init.write_text(installed[len(snippet):])
        check(init, count)
        assert module.is_symlink() and module.resolve() == (repo/'lua').resolve()
        module.unlink()
        assert init.read_text() == original and not module.is_symlink()

    link(repo/'lua')
    script = base/'actions.lua'
    shutil.copyfile(repo/'tests/actions.lua', script)
    check(script, 0)
    print('PASS: clean/custom, conflicts, repeat, cold start, failure isolation, rollback, uninstall, mocked actions')
