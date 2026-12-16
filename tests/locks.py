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
case "$*" in *" -e "*)
    # A failed wake can still be followed by the listener's claim.
    if [ "$WAKE" = claimed ]; then mv "$HOME/Library/Caches/parfocal/session-tab/stop.column" \
        "$HOME/Library/Caches/parfocal/session-tab/stop.column.claimed"; fi
    if [ -n "$WAKE" ]; then echo 'wake failed' >&2; exit 1; fi
    exit 0;;
esac
if [ -n "$RECOVERY_FAILURE" ]; then
    for arg in "$@"; do
        case "$arg" in status=*) echo "Stopped: recovery blocked: $RECOVERY_FAILURE" > "${arg#status=}";; esac
    done
    echo 'running: 1 timer; Ctrl-C to stop'
    exit 1
fi
echo $$ >> "$HOME/starts"
printf '%s\\n' "$@" > "$HOME/args"
while [ ! -f "$HOME/release" ]; do sleep .05; done
''')
    cli.chmod(0o700)
    cmd = ['/bin/sh', 'lua/toggle.sh', str(cli), 'lua', 'session', 'tab']
    env = dict(os.environ, HOME=tmp)
    def status():
        return subprocess.check_output(cmd + ['status'], env=env, text=True, timeout=2)

    for sid, wid in [('', 'tab'), ('session', '')]:
        invalid = subprocess.run(cmd[:-2]+[sid,wid], env=env, capture_output=True, timeout=2)
        assert invalid.returncode == 2 and not (home/'Library').exists()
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
            rejected = subprocess.run(cmd + ['column=1:block:a'], env=env, capture_output=True, timeout=2)
            assert rejected.returncode and not (lock/'stop').exists()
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
    (home/'release').unlink()
    (home/'args').unlink()
    request = ['column=8000003552:block:a', 'chrome_rows=0']
    proc = subprocess.Popen(cmd + request, env=env, start_new_session=True)
    try:
        wait(lambda: (home/'args').exists() and request[0] in (home/'args').read_text())
        assert request[1] in (home/'args').read_text().splitlines()
        assert f'uid={os.getuid()}' in (home/'args').read_text().splitlines()
        pending = lock/'stop.column'
        pending.write_text('pending')
        duplicate = subprocess.run(cmd + request, env=env, capture_output=True, timeout=2)
        assert duplicate.returncode and pending.read_text() == 'pending'
        pending.unlink()
        sender = subprocess.Popen(cmd + ['column=8000003553:block:b'], env=env)
        wait(pending.exists)
        assert pending.read_text().strip() == '8000003553:block:b'
        pending.rename(lock/'stop.column.claimed')  # The listener's claim.
        assert sender.wait(timeout=2) == 0
        (lock/'stop.column.claimed').unlink()
        lost = subprocess.run(cmd + request, env=env, capture_output=True, timeout=2)
        assert lost.returncode and not pending.exists() and not (lock/'stop').exists()
        claimed = lock/'stop.column.claimed'
        # Exactly one of the listener's claim and the sender's withdrawal wins.
        # A claim is delivery, even after a failed wake; a withdrawal is not.
        def send(request, **extra):
            return subprocess.run(cmd + [request], capture_output=True, timeout=2, env=dict(env, **extra))
        failed = send('column=8000003554:block:c', WAKE='lost')
        assert failed.returncode and not pending.exists() and not claimed.exists()
        late = send('column=8000003555:block:c', WAKE='claimed')
        assert late.returncode == 0 and b'not confirmed' not in late.stderr, late.stderr
        assert claimed.read_text().strip() == '8000003555:block:c' and not pending.exists()
        claimed.unlink()
        # The listener may claim the request just as the sender gives up.
        shim = home/'bin'
        shim.mkdir()
        (shim/'unlink').write_text('''#!/bin/sh
case "$1" in */stop.column) /bin/mv "$1" "$1.claimed";; esac
exec /bin/unlink "$@"
''')
        (shim/'unlink').chmod(0o700)
        path = f'{shim}:{os.environ["PATH"]}'
        raced = send('column=8000003556:block:c', PATH=path)
        assert raced.returncode == 0 and not raced.stderr, raced.stderr
        assert claimed.read_text().strip() == '8000003556:block:c' and not pending.exists()
        claimed.unlink()
        # A withdrawal that fails leaves a live request: never call it delivered.
        (shim/'unlink').write_text('#!/bin/sh\nexit 1\n')
        stuck = send('column=8000003557:block:c', PATH=path)
        assert stuck.returncode and b'may still run' in stuck.stderr and pending.exists()
        pending.unlink()
        assert len(starts.read_text().split()) == 3
        (home/'release').touch()
        assert proc.wait(timeout=2) == 0 and not lock.exists()
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
    print('PASS: column mode, one listener, queued request, claim races, failed wake and withdrawal, and tab-mode exclusion')
    journal = home/'Library/Application Support/parfocal/session-tab.json'
    first = '{"generation":"one","applied":{}}'
    second = '{"generation":"two","applied":{}}'
    journal.write_text(first)
    blocked = subprocess.run(cmd + request, env=env, capture_output=True, timeout=2)
    assert blocked.returncode and b'recovery pending' in blocked.stderr
    assert journal.read_text() == first and not lock.exists()
    failure = 'a different Rex app is connected. Use Status to Keep current layout.'
    result = subprocess.run(cmd, env=dict(env, RECOVERY_FAILURE=failure), text=True,
                            capture_output=True, timeout=2)
    assert result.returncode and result.stderr.strip() == 'Stopped: recovery blocked: '+failure
    assert failure in status().splitlines()[1] and journal.read_text() == first
    token = status().splitlines()[2]
    journal.write_text(second)
    for invalid in ('', token):
        result = subprocess.run(cmd + ['keep', invalid], env=env, capture_output=True, timeout=2)
        assert result.returncode and journal.read_text() == second
    assert status().startswith('Stopped: recovery blocked; see details')
    subprocess.run(cmd + ['keep', status().splitlines()[2]], env=env, check=True, timeout=2)
    assert not journal.exists() and status().startswith('Stopped: kept current layout')
    # A legacy directory is never safe to take over, even with a free guard.
    lock.mkdir()
    assert 'legacy' in status() and not (lock/'managed').exists()
    lock.rmdir()
    stage = lock.with_suffix('.stage')
    stage.mkdir()  # Interrupted before publishing managed.
    subprocess.run(cmd, env=env, check=True, timeout=2)
    assert not lock.exists() and not stage.exists()
    (home/'release').unlink()
    proc = subprocess.Popen(cmd, env=env)
    try:
        wait(lambda: (lock/'managed').exists())
        (lock/'extra').write_text('keep')
        (home/'release').touch()
        assert proc.wait(timeout=2) == 0
        assert (stage/'extra').read_text() == 'keep'
        assert 'cleanup' in status() and not lock.exists()
        blocked = subprocess.run(cmd, env=env, capture_output=True, timeout=2)
        assert blocked.returncode and (stage/'extra').read_text() == 'keep'
        (stage/'extra').unlink()
        subprocess.run(cmd, env=env, check=True, timeout=2)
        assert not lock.exists() and not stage.exists()
    finally:
        (home/'release').touch()
        proc.wait(timeout=2)
    print('PASS: status, orphan exclusion, crash recovery, guarded Keep, legacy exclusion and cleanup')
