"""Automated two-pane lifecycle and safety checks. No existing session targets."""
import json
import subprocess as sp
import tempfile
import time
import uuid
from pathlib import Path

from focus import CHILD, REX, rex


def exercise(sid, case, log):
    def call(method, **args):
        return json.loads(rex('api', 'call', '-s', sid, 'session.'+method, json.dumps(args)))

    def view():
        return call('view')

    initial = view()
    wid = initial['active_window_id']
    top = initial['windows'][0]['focused_block_id']
    bottom = rex('split', '-s', sid, '--split=below', '--ratio=37', *CHILD)

    def check(target, expected):
        v = view()
        w = next(w for w in v['windows'] if w['window_id'] == wid)
        s = w['layers'][0]['layout']['split']
        assert (s['before']['block_id'], s['after']['block_id']) == (top, bottom)
        assert w['focused_block_id'] == target
        assert abs(s['ratio'] - expected) < 1e-8, (s['ratio'], expected)
        return v['revision']

    def focus(target):
        return call('focus_block', block_id=target)['revision']

    def manual():
        call('resize_pane', before_block_id=top, after_block_id=bottom,
             direction='vertical', ratio=.57)
        time.sleep(.12)
        check(bottom, .57)

    def output():
        return Path(log.name).read_text()

    check(bottom,.63)
    duration = 5 if case == 'normal' else 1.2
    proc = sp.Popen([*REX, 'do', '-s', sid, 'tests/fixture.lua', 'sid='+sid, 'wid='+wid,
                     'top='+top, 'bottom='+bottom, 'seconds='+str(duration), '--fail-fast'], stdout=log)
    try:
        for _ in range(80):
            if 'resize ' in output() or proc.poll() is not None:
                break
            time.sleep(.01)
        first = check(bottom,.2)
        if case == 'normal':
            time.sleep(.25)
            assert first == check(bottom,.2) == focus(bottom)
            for i in range(6):
                target = top if i%2 == 0 else bottom
                rev = focus(target)
                time.sleep(.10)
                assert check(target, .8 if target == top else .2) == rev + 1
            manual()
            call('zoom_block', block_id=bottom, zoom=True)
            time.sleep(.1)
            check(bottom,.57)
            call('zoom_block', block_id=bottom, zoom=False)
            time.sleep(.1)
            check(bottom,.57)
            rex('run', '-s', sid, *CHILD)
            time.sleep(.1)
            assert view()['active_window_id'] != wid
            check(bottom,.57)
            call('focus_window', window_id=wid)
            time.sleep(.1)
            check(bottom,.57)
            focus(top)
            time.sleep(.12)
            check(top,.8)
            script = '''for i=1,41 do assert(rex.session.focus_block{
              block_id=i%2==1 and rex.args.bottom or rex.args.top}) end'''
            rex('do', '-s', sid, '-e', script, 'top='+top, 'bottom='+bottom)
            time.sleep(.2)
            settled = check(bottom,.2)
            time.sleep(.2)
            assert settled == check(bottom,.2)
        elif case == 'manual':
            manual()
        elif case == 'zoom':
            call('zoom_block', block_id=bottom, zoom=True)
        elif case == 'topology':
            rex('split', '-s', sid, '--split=below', *CHILD)
        status = proc.wait(timeout=duration+2)
        assert (status != 0) == (case == 'topology'), output()
        # A stop diagnostic can say "restore skipped" without a write.
        operations = [line.split()[0] for line in output().splitlines()
                      if line.startswith(('restore ', 'resize '))]
        if case == 'normal':
            check(bottom,.63)
            assert operations.count('restore') == 1
        else:
            assert operations == ['resize'], output()
            if case == 'topology':
                assert 'unexpected pair' in output()
            else:
                check(bottom,.57 if case == 'manual' else .2)
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=3)
        print(case, output(), sep='\n')


if __name__ == '__main__':
    for case in ['normal','manual','zoom','topology']:
        sid = rex('new', 'pf-auto-'+uuid.uuid4().hex, *CHILD)
        if not sid.startswith('session:'):
            raise RuntimeError(sid)
        try:
            with tempfile.NamedTemporaryFile() as log:
                exercise(sid, case, log)
        finally:
            rex('kill', sid)
        print('PASS:', case)
