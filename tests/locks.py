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
    base = home/'Library/Caches/parfocal'
    store = home/'Library/Application Support/parfocal'
    lock = store/'session-tab'
    old_lock = base/'session-tab'
    cli = home/'fake-rex'
    cli.write_text('''#!/bin/sh
case "$*" in *" -e "*)
    printf '%s\n' "$*" > "$HOME/wake-args"
    # A failed wake can still be followed by the listener's claim.
    if [ "$WAKE" = claimed ]; then mv "$HOME/Library/Application Support/parfocal/session-tab/stop.column" \
        "$HOME/Library/Application Support/parfocal/session-tab/stop.column.claimed"; fi
    if [ "$WAKE" = stopclaimed ]; then rm -f "$HOME/Library/Application Support/parfocal/session-tab/stop"; fi
    if [ "$WAKE" = hang ]; then sleep 5; fi
    if [ -n "$WAKE" ]; then echo 'wake failed' >&2; exit 1; fi
    exit 0;;
esac
if [ -n "$RECOVERY_FAILURE" ]; then
    for arg in "$@"; do
        case "$arg" in status=*)
            path=${arg#status=}
            printf 'state=stopped category=blocked code=legacy_app\nStopped: recovery blocked: last observed: %s\nlast observed 2026-12-16 00:00:00 | revision - | wrapper pid 1\n' "$RECOVERY_FAILURE" > "$path"
            ;;
        esac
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
    record = store/'session-tab.status'
    def parts():
        return status().splitlines()
    def expect(human, observed, meta, token=''):
        assert parts() == [human, observed, token, meta], parts()
    assert parts()[0].startswith('Off:') and parts()[3].startswith('state=off ') and not lock.exists()
    starts = home/'starts'
    for generation in (1, 2):
        proc = subprocess.Popen(cmd, env=env, start_new_session=True)
        try:
            wait(lambda: starts.exists() and len(starts.read_text().split()) == generation)
            assert status().startswith('Starting:')
            record.write_text('state=active category=none code=none\nActive: managing this tab\nlast observed 2026-12-16 00:00:00 | revision 1 | wrapper pid 1\n')
            expect('Active: managing this tab', 'last observed 2026-12-16 00:00:00 | revision 1 | wrapper pid 1', 'state=active category=none code=none')
            record.write_text('state=paused category=none code=none\nPaused: shared session\nlast observed 2026-12-16 00:00:00 | revision 2 | wrapper pid 1\n')
            expect('Paused: shared session', 'last observed 2026-12-16 00:00:00 | revision 2 | wrapper pid 1', 'state=paused category=none code=none')
            assert not (lock/'stop').exists()
            rejected = subprocess.run(cmd + ['column=1:block:a'], env=env, capture_output=True, timeout=2)
            assert rejected.returncode and not (lock/'stop').exists()
            if generation == 1:
                proc.kill()
                proc.wait()
                assert parts()[0] == 'Paused: shared session' and parts()[3].startswith('state=paused ')
            subprocess.run(cmd, env=env, check=True, timeout=2)
            assert (lock/'stop').exists() and len(starts.read_text().split()) == generation
            if generation == 2:
                record.write_text('state=stopped category=disabled code=disabled\nStopped: disabled\nlast observed 2026-12-16 00:00:00 | revision 3 | wrapper pid 1\n')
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
            assert parts()[0].startswith('Stopped: unexpected exit') and parts()[1].startswith('log: ')
        else:
            expect('Stopped: disabled', 'last observed 2026-12-16 00:00:00 | revision 3 | wrapper pid 1', 'state=stopped category=disabled code=disabled')
    (home/'release').unlink()
    (home/'args').unlink()
    request = ['column=8000003552:block:a', 'chrome_rows=0']
    proc = subprocess.Popen(cmd + request, env=env, start_new_session=True)
    try:
        wait(lambda: (home/'args').exists() and request[0] in (home/'args').read_text())
        assert request[1] in (home/'args').read_text().splitlines()
        assert f'uid={os.getuid()}' in (home/'args').read_text().splitlines()
        assert '--timeout=2s' in (home/'wake-args').read_text()
        # A failed stop wake removes the marker it wrote, so it cannot fire later.
        wake_fail = subprocess.run(cmd, env=dict(env, WAKE='lost'), capture_output=True, timeout=2)
        assert wake_fail.returncode and b'not confirmed' in wake_fail.stderr, wake_fail
        assert not (lock/'stop').exists()
        stop_claimed = subprocess.run(cmd, env=dict(env, WAKE='stopclaimed'), capture_output=True, timeout=2)
        assert stop_claimed.returncode == 0 and b'stop claimed' in stop_claimed.stdout, stop_claimed
        # A hung wake is killed at its wall-clock deadline and releases probes.
        hung_start = time.time()
        hung = subprocess.run(cmd, env=dict(env, WAKE='hang'), capture_output=True, timeout=8)
        hung_elapsed = time.time() - hung_start
        assert hung.returncode and 1.5 <= hung_elapsed < 5, (hung_elapsed, hung.stderr)
        assert not (lock/'stop').exists()
        recovered = subprocess.run(cmd + ['status'], env=env, capture_output=True, text=True, timeout=2)
        assert recovered.returncode == 0 and recovered.stdout.splitlines()[0] != 'Busy: another operation holds the tab probe; retry'
        pending = lock/'stop.column'
        pending.write_text('pending')
        duplicate = subprocess.run(cmd + request, env=env, capture_output=True, timeout=2)
        assert duplicate.returncode and pending.read_text() == 'pending'
        pending.unlink()
        sender = subprocess.Popen(cmd + ['column=8000003553:block:b'], env=env)
        wait(pending.exists)
        assert pending.read_text().strip() == '8000003553:block:b'
        pending.rename(lock/'stop.column.claimed')  # The listener's claim.
        assert sender.wait(timeout=5) == 0
        (lock/'stop.column.claimed').unlink()
        lost = subprocess.run(cmd + request, env=env, capture_output=True, timeout=5)
        assert lost.returncode and not pending.exists() and not (lock/'stop').exists()
        claimed = lock/'stop.column.claimed'
        # Exactly one of the listener's claim and the sender's withdrawal wins.
        # A claim is delivery, even after a failed wake; a withdrawal is not.
        def send(request, **extra):
            return subprocess.run(cmd + [request], capture_output=True, timeout=5, env=dict(env, **extra))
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
        # An old listener (no claim marker) keeps its stop marker on wake failure.
        (store/'session-tab.claim').unlink()
        old_stop = subprocess.run(cmd, env=dict(env, WAKE='lost'), capture_output=True, timeout=5)
        assert old_stop.returncode and (lock/'stop').exists()
        (lock/'stop').unlink()
        (store/'session-tab.claim').write_text('')
        # A retry's failed wake must not withdraw an earlier delivered stop.
        first_stop = subprocess.run(cmd, env=env, capture_output=True, timeout=5)
        assert first_stop.returncode == 0 and (lock/'stop').exists()
        second_stop = subprocess.run(cmd, env=dict(env, WAKE='lost'), capture_output=True, timeout=5)
        assert second_stop.returncode and b'may still run' in second_stop.stderr
        assert (lock/'stop').exists()
        (lock/'stop').unlink()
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
    assert result.returncode and result.stderr.strip() == 'Stopped: recovery blocked: last observed: '+failure
    assert failure in parts()[1] and journal.read_text() == first
    token = parts()[2]
    journal.write_text(second)
    for invalid in ('', token):
        result = subprocess.run(cmd + ['keep', invalid], env=env, capture_output=True, timeout=2)
        assert result.returncode and journal.read_text() == second
    assert parts()[0] == 'Stopped: recovery blocked; see details' and parts()[1] == 'last observed: '+failure
    subprocess.run(cmd + ['keep', parts()[2]], env=env, check=True, timeout=2)
    assert not journal.exists() and parts()[0] == 'Stopped: kept current layout' and parts()[3] == 'state=stopped category=kept code=kept'
    # A legacy directory is never safe to take over, even with a free guard.
    lock.mkdir()
    assert 'legacy' in parts()[0] and not (lock/'managed').exists()
    lock.rmdir()
    # Pre-guard Caches directories are also legacy and must block startup.
    old_lock.mkdir(parents=True, exist_ok=True)
    assert 'legacy' in parts()[0]
    legacy_start = subprocess.run(cmd, env=env, capture_output=True, timeout=2)
    assert legacy_start.returncode and b'legacy' in legacy_start.stderr
    assert not (old_lock/'managed').exists()
    old_lock.rmdir()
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
        assert 'cleanup' in parts()[0] and not lock.exists()
        blocked = subprocess.run(cmd, env=env, capture_output=True, timeout=2)
        assert blocked.returncode and (stage/'extra').read_text() == 'keep'
        (stage/'extra').unlink()
        subprocess.run(cmd, env=env, check=True, timeout=2)
        assert not lock.exists() and not stage.exists()
    finally:
        (home/'release').touch()
        proc.wait(timeout=2)
    # An old two-line status file still parses for a running pre-upgrade listener.
    record.unlink(missing_ok=True)
    legacy_record = base/'session-tab.status'
    legacy_record.write_text('Stopped: legacy stop\nlast observed old | revision 1 | wrapper pid 9\n')
    assert parts() == ['Stopped: legacy stop', 'last observed old | revision 1 | wrapper pid 9', '', 'state=stopped category=stopped code=none'], parts()
    legacy_record.unlink(missing_ok=True)
    assert (home/'Library/Application Support/parfocal/session-tab.guard').exists()
    # Purging Caches (status, lock dir, legacy guard) must not free the new guard.
    (home/'release').unlink(missing_ok=True)
    args = home/'args'
    args.unlink(missing_ok=True)
    proc = subprocess.Popen(cmd, env=env, start_new_session=True)
    import shutil
    try:
        wait(lambda: args.exists())
        before = len(starts.read_text().split())
        shutil.rmtree(home/'Library/Caches/parfocal', ignore_errors=True)
        # The new guard still reports busy: this stop is delivered, not a new start.
        probe = subprocess.run(cmd, env=env, capture_output=True, timeout=2)
        assert probe.returncode == 0 and b'Stopping:' in probe.stdout, probe
        assert (lock/'managed').exists()
        assert len(starts.read_text().split()) == before
        (home/'release').touch()
        assert proc.wait(timeout=2) == 0
    finally:
        if proc.poll() is None:
            proc.kill(); proc.wait()
    record.unlink(missing_ok=True)
    # While an old listener holds only the legacy guard, its status wins over
    # a stale persistent status file from a previous new-version run.
    store.mkdir(parents=True, exist_ok=True)
    base.mkdir(parents=True, exist_ok=True)
    (store/'session-tab.status').write_text('state=stopped category=stopped code=old\nStopped: stale\nlast observed old\n')
    (base/'session-tab.status').write_text('state=paused category=none code=none\nPaused: legacy live\nlast observed legacy\n')
    legacy_guard = base/'session-tab.guard'
    legacy_guard.touch()
    legacy_holder = subprocess.Popen(['/usr/bin/lockf', '-s', str(legacy_guard), '/bin/sleep', '3'])
    try:
        wait(lambda: legacy_holder.poll() is None)
        time.sleep(.1)
        legacy_out = parts()
        assert legacy_out[0] == 'Paused: legacy live' and legacy_out[3].startswith('state=paused '), legacy_out
    finally:
        legacy_holder.kill(); legacy_holder.wait()
    (store/'session-tab.status').unlink(missing_ok=True)
    (base/'session-tab.status').unlink(missing_ok=True)
    # A persistent failure log is surfaced even when Caches is empty.
    (store/'session-tab.log').write_text('startup failed\n')
    log_out = parts()
    assert log_out[0].startswith('Stopped: unexpected exit') and 'session-tab.log' in log_out[1], log_out
    (store/'session-tab.log').unlink(missing_ok=True)
    # A stalled probe holder returns a bounded busy status instead of hanging.
    probe = home/'Library/Application Support/parfocal/session-tab.probe'
    holder = subprocess.Popen(['/usr/bin/lockf', '-s', str(probe), '/bin/sleep', '4'])
    try:
        wait(lambda: holder.poll() is None)
        time.sleep(.1)
        started = time.time()
        busy_status = subprocess.run(cmd + ['status'], env=env, capture_output=True, text=True, timeout=5)
        elapsed = time.time() - started
        assert 1.8 <= elapsed < 3.5, elapsed
        assert busy_status.returncode == 0 and busy_status.stdout.splitlines()[0] == 'Busy: another operation holds the tab probe; retry'
        assert busy_status.stdout.splitlines()[3] == 'state=unknown category=busy code=busy'
    finally:
        holder.kill(); holder.wait()
    print('PASS: status, orphan exclusion, crash recovery, guarded Keep, legacy exclusion and cleanup')
