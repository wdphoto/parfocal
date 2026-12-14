"""Check a local clone (or pending edits) without reloading live configuration."""
import argparse
import json
import shutil
import subprocess as sp
import tempfile
from pathlib import Path


def check(path, count):
    result = sp.run(['rex', '--autostart=false', 'config', 'check', str(path)],
                    text=True, check=True, capture_output=True)
    assert f'actions: {count}' in result.stdout.splitlines(), result.stdout


def install(module, root, init, snippet):
    # As in docs/install.md, creating a new link must succeed before editing.
    module.symlink_to(root, target_is_directory=True)
    with init.open('ab') as config:
        config.write(snippet)


parser = argparse.ArgumentParser()
parser.add_argument('--working-tree', action='store_true', help='test uncommitted source instead of HEAD')
args = parser.parse_args()
source = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='pf install ') as tmp:
    base = Path(tmp)
    repo = source if args.working_tree else base/'checkout'
    if not args.working_tree:
        sp.run(['git', 'clone', '-q', '--local', str(source), str(repo)], check=True)
    config = base/'rex'
    config.mkdir()
    init = config/'custom account.lua'
    module = config/'parfocal'
    cli = shutil.which('rex')
    assert cli and Path(cli).is_absolute()
    snippet = f'require("parfocal.action")({json.dumps(str(module))},{json.dumps(cli)})\n'.encode()
    unrelated = b'rex.action{name="existing", title="Existing", run=function() end}\n'
    for original, count in [(b'', 0), (unrelated, 1)]:
        init.write_bytes(original)
        check(init, count)
        install(module, repo/'lua', init, snippet)
        check(init, count + 2)
        try:
            install(module, repo/'lua', init, snippet)
        except FileExistsError:
            pass
        else:
            raise AssertionError('repeat setup must stop at the existing link')
        assert init.read_bytes() == original + snippet
        assert module.is_symlink() and module.resolve() == (repo/'lua').resolve()

        # Simulate switching revisions at a stable path using a disposable copy.
        # Never write through a symlink into the actual checkout.
        candidate = base/'upgrade'
        shutil.copytree(repo/'lua', candidate)
        module.unlink()
        module.symlink_to(candidate, target_is_directory=True)
        broken = candidate/'action.lua'
        saved = broken.read_bytes()
        broken.write_text('error("broken upgrade")\n')
        failed = sp.run(['rex', '--autostart=false', 'config', 'check', str(init)],
                        text=True, capture_output=True)
        assert failed.returncode and 'broken upgrade' in failed.stdout + failed.stderr
        broken.write_bytes(saved)
        check(init, count + 2)
        assert init.read_bytes() == original + snippet
        module.unlink()
        module.symlink_to(repo/'lua', target_is_directory=True)
        shutil.rmtree(candidate)
        # Remove just our snippet, then verify the user's config before unlinking.
        installed = init.read_bytes()
        assert installed.endswith(snippet)
        init.write_bytes(installed[:-len(snippet)])
        check(init, count)
        module.unlink()
        assert init.read_bytes() == original and not module.is_symlink()

    module.symlink_to(repo/'lua', target_is_directory=True)
    script = config/'actions.lua'
    shutil.copyfile(repo/'tests/actions.lua', script)
    check(script, 0)
    print('PASS:', 'working tree' if args.working_tree else 'clean clone',
          'empty/custom configs, mocked actions, repeat setup, rollback and uninstall')
