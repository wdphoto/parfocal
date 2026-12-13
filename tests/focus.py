"""Run from repo root with python3 tests/focus.py. Creates only a fresh, expiring session."""
import json
import statistics
import subprocess as sp
import tempfile
import time
import uuid
from pathlib import Path

REX = ['rex', '--autostart=false']
CHILD = ['--shell=none', '--', '/bin/sleep', '90']
COUNT = 10
QUIET = 0.12


def rex(*args):
    return sp.check_output([*REX, *args], text=True, timeout=6).strip()


def test(sid, label, log, mode):
    def call(method, **args):
        return json.loads(rex('api', 'call', '-s', sid, 'session.' + method, json.dumps(args)))

    view = call('view')
    assert view['label'] == label and view['session_id'] == sid
    wid = view['active_window_id']
    top = view['windows'][0]['focused_block_id']
    bottom = rex('split', '-s', sid, '--split=below', *CHILD)
    assert bottom.startswith('block:') and bottom != top
    time.sleep(.25)
    proc = sp.Popen([*REX, 'do', '-s', sid, 'diagnostics/focus.lua', 'sid='+sid,
                     'wid='+wid, 'mode='+mode, '--for', '45s', '--fail-fast'], stdout=log)

    def rows():
        assert proc.poll() is None, 'observer stopped'
        return [line.split() for line in Path(log.name).read_text().splitlines()]

    def check(name, action, expected, active='true', zoom='false', silent=False):
        start = len(rows())
        before = call('view')['revision']
        result = action()
        time.sleep(QUIET)
        if silent == 'optional':
            silent = result['revision'] == before
            assert call('view')['revision'] == result['revision']
        notifications = rows()[start:]
        events = [r for r in notifications if r[0] == 'event']
        print(name, len(notifications), 'events,', len(events), 'reads')
        if silent:
            assert not notifications, notifications
        else:
            assert events and events[-1][3] == expected, events
            assert events[-1][5:7] == [active, zoom], events
            assert int(events[-1][2]) == call('view')['revision'], events
        return events

    try:
        for _ in range(100):
            if rows():
                break
            time.sleep(.02)
        assert rows()[0][:1] == ['ready'] and rows()[0][3] == bottom
        check('idle', lambda: time.sleep(1), bottom, silent=True)
        check('repeat', lambda: call('focus_block', block_id=bottom), bottom, silent=True)
        for mode in ['focus_block', 'focus_direction']:
            for i in range(COUNT):
                target = bottom if i % 2 else top
                args = {'block_id': target} if mode == 'focus_block' else {
                    'direction': 'down' if i % 2 else 'up'}
                events = check(mode, lambda: call(mode, **args), target)
                assert sum(row[4] == 'true' for row in events) == 1
        for state in [True, False]:
            check('zoom', lambda: call('zoom_block', block_id=bottom, zoom=state),
                  bottom, zoom=str(state).lower())
        for ratio, repeat in [(.65, False), (.65, True), (.5, False)]:
            events = check('divider '+str(ratio), lambda: call('resize_pane', direction='vertical',
                           before_block_id=top, after_block_id=bottom, ratio=ratio), bottom,
                           silent='optional' if repeat else False)
            assert all(row[4] == 'false' for row in events)
        check('other window', lambda: rex('run', '-s', sid, *CHILD), bottom, active='false')
        check('return', lambda: call('focus_window', window_id=wid), bottom)
        def burst():
            script = '''for i=1,41 do assert(rex.session.focus_block{
              block_id=i%2==1 and rex.args.top or rex.args.bottom}) end'''
            rex('do', '-s', sid, '-e', script, 'top='+top, 'bottom='+bottom)
        events = check('burst x41', burst, top)
        print('burst distinct snapshots', len({e[2] for e in events}))
        times = sorted(float(row[-1]) for row in rows() if row[0] == 'event')
        print('view ms median/max', statistics.median(times), max(times))
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=4)


def run(mode):
    print(mode)
    label = 'pf-test-' + uuid.uuid4().hex
    sid = rex('new', label, *CHILD)
    if not sid.startswith('session:'):
        raise RuntimeError(sid)
    try:
        with tempfile.NamedTemporaryFile() as log:
            test(sid, label, log, mode)
    finally:
        rex('kill', sid)


if __name__ == '__main__':
    for mode in ['raw', 'filtered']:
        run(mode)
