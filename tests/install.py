"""Check an isolated clone without changing live configuration."""
import json
import shutil
import subprocess as sp
import tempfile
from pathlib import Path


def check(path, count):
    result = sp.run(['rex','--autostart=false','config','check',str(path)],
                    text=True, check=True, capture_output=True)
    assert f'actions: {count}' in result.stdout.splitlines(), result.stdout


with tempfile.TemporaryDirectory(prefix='pf install ') as tmp:
    base = Path(tmp)
    repo = base/'checkout'
    sp.run(['git','clone','-q','--local',str(Path(__file__).resolve().parents[1]),str(repo)],check=True)
    config = base/'rex'
    config.mkdir()
    init = config/'custom account.lua'
    init.write_text('-- unrelated preferences stay here\n')
    original = init.read_bytes()
    check(init,0)
    module = config/'parfocal'
    module.symlink_to(repo/'lua',target_is_directory=True)
    cli = shutil.which('rex')
    assert cli and Path(cli).is_absolute()
    snippet = 'require("parfocal.action")('+json.dumps(str(module))+','+json.dumps(cli)+')\n'
    init.write_bytes(original + snippet.encode())
    count = (repo/'lua/action.lua').read_text().count('rex.action{')
    assert count >= 1
    check(init,count)
    init.write_bytes(original)
    module.unlink()
    check(init,0)
    assert init.read_bytes() == original and not module.exists()
    print('PASS: clean clone, staged config,',count,'actions, uninstall without reload')
