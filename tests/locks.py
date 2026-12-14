"""Crash the real toggle wrapper and a fake CLI in an isolated HOME."""
import os
import signal
import subprocess
import tempfile
import time
from pathlib import Path


def wait(predicate):
    for _ in range(150):
        if predicate():
            return
        time.sleep(.02)
    raise AssertionError('toggle timeout')


with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    lock = home/'Library/Caches/parfocal/session-tab'
    cli = home/'fake-rex'
    cli.write_text('''#!/bin/sh
case "$*" in *" -e "*) exit 0;; esac
echo $$ >> "$HOME/starts"
while [ ! -f "$HOME/release" ]; do sleep .05; done
''')
    cli.chmod(0o700)
    cmd = ['/bin/sh', 'lua/toggle.sh', str(cli), 'lua', 'session', 'tab']
    env = dict(os.environ, HOME=tmp)
    def status():
        return subprocess.check_output(cmd + ['status'], env=env, text=True, timeout=2)

    record = lock.with_suffix('.status')
    assert status().startswith('Off:') and not lock.exists()
    starts = home/'starts'
    for generation in (1, 2):
        proc = subprocess.Popen(cmd, env=env, start_new_session=True)
        try:
            wait(lambda: starts.exists() and len(starts.read_text().split()) == generation)
            assert status().startswith('Starting:')
            record.write_text('Active: managing this tab\nrevision 1\n')
            assert status() == record.read_text()
            record.write_text('Paused: shared session\nrevision 2\n')
            assert status() == record.read_text()
            assert not (lock/'stop').exists()
            if generation == 1:
                proc.kill()
                proc.wait()
                assert status().startswith('Paused:')
            subprocess.run(cmd, env=env, check=True, timeout=2)
            assert (lock/'stop').exists() and len(starts.read_text().split()) == generation
            if generation == 2:
                record.write_text('Stopped: disabled\nrevision 3\n')
                (home/'release').touch()
                assert proc.wait(timeout=2) == 0 and not lock.exists()
        finally:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait()
            time.sleep(.15)
        if generation == 1:
            assert status().startswith('Stopped: unexpected exit')
        else:
            assert status() == record.read_text()
    journal = home/'Library/Application Support/parfocal/session-tab.json'
    journal.write_text('first')
    token = status().splitlines()[2]
    journal.write_text('second')
    for invalid in ('', token):
        result = subprocess.run(cmd + ['keep', invalid], env=env, capture_output=True, timeout=2)
        assert result.returncode and journal.read_text() == 'second'
    assert status().startswith('Stopped: recovery pending')
    subprocess.run(cmd + ['keep', status().splitlines()[2]], env=env, check=True, timeout=2)
    assert not journal.exists() and status().startswith('Stopped: kept current layout')
    print('PASS: status, orphan exclusion, crash recovery, guarded Keep, stop and cleanup')
