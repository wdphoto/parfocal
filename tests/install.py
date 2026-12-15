"""Exercise the documented link check and protected config in isolation."""
import argparse
import json
import shutil
import subprocess as sp
import sys
import tempfile
import textwrap
from pathlib import Path

from cold_start import cold_actions


def check(path, count, diagnostic=''):
    result = sp.run([cli, '--autostart=false', 'config', 'check', str(path)],
                    text=True, check=True, capture_output=True)
    output = result.stdout + result.stderr
    assert f'actions: {count}' in output.splitlines(), output
    assert ('Parfocal load failed:' in output) == bool(diagnostic), output
    assert diagnostic in output, output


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
    # Exercise the current migration instructions against either installed revision.
    guide = (source/'docs/install.md').read_text()
    link_check = textwrap.dedent(guide.split("<<'PY'\n")[1].split('\n   PY')[0])
    snippet = guide.split('```lua\n')[1].split('```')[0]
    snippet = snippet.replace("'/absolute/config/parfocal'", json.dumps(str(module)))
    snippet = snippet.replace("'/absolute/bin/rex'", json.dumps(cli))
    unrelated = 'rex.action{name="existing", title="Existing", run=function() end}\n'
    healthy = {'parfocal_toggle', 'parfocal_status'}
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
        link(repo/'lua')
        init.write_text(snippet + original)
        link(repo/'lua')  # exact existing link: no second registration
        assert init.read_text() == snippet + original
        check(init, count + 2)
        assert cold_actions(cli, init) == healthy | ({'existing'} if original else set())
        if original:
            module.unlink()
            # The unrelated action is deliberately registered AFTER Parfocal.
            fallback = {'parfocal_load_error', 'existing'}
            check(init, 2, 'parfocal.action')
            assert cold_actions(cli, init) == fallback
            candidate = base/'upgrade'
            shutil.copytree(repo/'lua', candidate)
            link(candidate)
            (candidate/'platform/macos.lua').unlink()
            check(init, 2, 'parfocal.platform.macos')
            assert cold_actions(cli, init) == fallback
            for code, reason in [('not valid lua !!!', 'action.lua'),
                                 ('return function() error("broken setup") end', 'broken setup')]:
                (candidate/'action.lua').write_text(code)
                check(init, 2, reason)
            assert cold_actions(cli, init) == fallback
            module.unlink()
            link(repo/'lua')
            check(init, 3)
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
