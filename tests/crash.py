"""Kill only a test-owned controller group, then re-enable in the same tab."""
import json
import os
import shutil
import signal
import subprocess as sp
import sys
import time
from pathlib import Path
from focus import CHILD, rex
from workloads import visible


def exercise(sid, work, label):
    def window():
        v = json.loads(rex('api','call','-s',sid,'session.view','{}'))
        assert v['label']==label and v['session_id']==sid
        w, = v['windows']
        return w

    def ratio():
        return window()['layers'][0]['layout']['split']['ratio']

    def wait(test):
        for _ in range(50):
            if test(): return
            time.sleep(.06)
        raise AssertionError((ratio(),lock.exists()))

    top = window()['focused_block_id']
    wid = window()['window_id']
    lock = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+wid)
    assert not lock.exists()
    rex('split','-s',sid,'--split=below',*CHILD)
    time.sleep(.8)
    cmd = ['/bin/sh','lua/toggle.sh',shutil.which('rex'),str(Path('lua').resolve()),sid,wid]
    journal = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+wid+'.json')
    def toggle(*args, ok=True):
        r = sp.run(cmd+list(args), capture_output=True, text=True, timeout=6)
        assert (r.returncode == 0) == ok, (r.returncode,r.stderr)
        return r.stdout.splitlines()

    initial = ratio()
    assert not journal.exists()
    bottom = window()['focused_block_id']
    def drag(value):
        rex('api','call','-s',sid,'session.resize_pane',json.dumps(dict(
            before_block_id=top,after_block_id=bottom,direction='vertical',ratio=value)))

    def crash(release=False):
        p = sp.Popen(cmd,start_new_session=True)
        try:
            wait(lambda: ratio()<.4 and journal.exists() and json.loads(journal.read_text())['applied'])
            expanded = ratio()
            if release:
                drag(.57)
                wait(lambda: not json.loads(journal.read_text())['applied'])
            assert p.poll() is None and (lock/'managed').exists()
            os.killpg(p.pid,signal.SIGKILL)
            p.wait(timeout=2)
            assert lock.exists()
            wait(lambda: toggle('status')[0].startswith('Stopped: recovery pending'))
            return expanded
        finally:
            if p.poll() is None:
                os.killpg(p.pid,signal.SIGKILL)
                p.wait()

    expanded = crash()
    old_token = toggle('status')[2]
    assert ratio()==expanded and expanded!=initial
    toggle()
    assert not journal.exists() and not lock.exists() and ratio()==initial
    print('PASS: crash → recovery-only toggle restores PRE-enable ratio')

    crash()
    assert toggle('status')[2] != old_token
    toggle('keep',old_token,ok=False)
    assert journal.exists()
    drag(.56)
    toggle()
    assert ratio()==.56 and not journal.exists()
    expanded = crash(release=True)
    drag(expanded)
    toggle()
    assert ratio()==expanded and not journal.exists()
    print('PASS: manual drag and persisted release survive recovery')

    drag(initial)
    expanded = crash()
    record = json.loads(journal.read_text())
    for bad in [dict(record,app='different'),dict(record,layer='different'),
                dict(record,window='different'),dict(record,original={'block_id':top},applied={})]:
        journal.write_text(json.dumps(bad))
        toggle(ok=False)
        assert journal.exists() and ratio()==expanded and not lock.exists()
    journal.write_text('invalid')
    toggle(ok=False)
    token = toggle('status')[2]
    journal.write_text(json.dumps(dict(record,applied={})))
    toggle('keep',token,ok=False)
    assert journal.exists() and ratio()==expanded
    toggle()
    assert ratio()==expanded and not journal.exists()
    print('PASS: identity, topology, corrupt record, stale Keep and unconfirmed write')

    drag(initial)
    expanded = crash()
    toggle('keep',toggle('status')[2])
    assert ratio()==expanded and not journal.exists()
    print('PASS: explicit Keep discards recovery without layout writes')


if __name__=='__main__':
    visible(sys.argv[1],'normal',exercise)
