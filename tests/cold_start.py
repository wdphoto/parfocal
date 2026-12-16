"""Read a disposable Rex server's first action list without using the live socket."""
import json
import os
from pathlib import Path
import subprocess as sp
import tempfile
import time


def cold_inventory(cli, config, *, require_keymap=True):
    # Short path for macOS Unix sockets. No inherited Rex connection or session.
    with tempfile.TemporaryDirectory(dir='/tmp', prefix='pf-') as home:
        endpoint = 'unix://' + home + '/rex.sock'
        env = {'HOME': home, 'PATH': os.environ['PATH'], 'TMPDIR': home}
        with tempfile.TemporaryFile() as log:
            server = sp.Popen([cli, '--autostart=false', 'server', 'run',
                               '--listen', endpoint, '--restore=false', '--tailscale=false',
                               '--state-dir', home + '/state', '--config', str(config)],
                              env=env, cwd=home, stdin=sp.DEVNULL, stdout=log, stderr=log)
            try:
                for _ in range(100):
                    if server.poll() is not None:
                        break
                    if Path(home, 'rex.sock').exists():
                        cmd = [cli, '--autostart=false', '--server', endpoint, '--timeout=2s']
                        info = sp.run(cmd + ['whoami', '--json'], env=env, capture_output=True)
                        if info.returncode == 0:
                            assert json.loads(info.stdout)['pid'] == server.pid
                            data = json.loads(sp.check_output(cmd + ['actions', '--json'], env=env))
                            actions = {a['name'] for a in data['actions'] if a['kind'] == 'lua'}
                            if not require_keymap:
                                return actions, None
                            keymap = sp.run(cmd + ['keymap', '--json'], env=env,
                                            capture_output=True, text=True)
                            if keymap.returncode != 0:
                                raise RuntimeError(
                                    'keymap --json failed: ' + (keymap.stderr or keymap.stdout))
                            data = json.loads(keymap.stdout)
                            bindings = {
                                (tuple(b['keys']), b['action'])
                                for b in data.get('bindings', [])
                            }
                            return actions, bindings
                    time.sleep(.05)
                log.seek(0)
                raise RuntimeError(log.read().decode(errors='replace')[-1200:])
            finally:
                if server.poll() is None:
                    server.terminate()
                    try:
                        server.wait(timeout=5)
                    except sp.TimeoutExpired:
                        server.kill()
                        server.wait()
                        raise


def cold_actions(cli, config):
    return cold_inventory(cli, config, require_keymap=False)[0]
