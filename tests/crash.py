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
    lock = Path.home()/'Library/Caches/parfocal'/(sid+'-'+wid)
    assert not lock.exists()
    rex('split','-s',sid,'--split=below',*CHILD)
    time.sleep(.8)
    cmd = ['/bin/sh','lua/toggle.sh',shutil.which('rex'),str(Path('lua').resolve()),sid,wid]
    for attempt in (1,2):
        p = sp.Popen(cmd,start_new_session=True)
        try:
            if attempt==1:
                wait(lambda: ratio()<.4)
                baseline = ratio()
                assert p.poll() is None and (lock/'managed').exists()
                os.killpg(p.pid,signal.SIGKILL)
                p.wait(timeout=2)
                assert lock.exists()
                time.sleep(.5)
                rex('api','call','-s',sid,'session.focus_block',json.dumps(dict(block_id=top)))
                time.sleep(.5)
                assert ratio()==baseline
            else:
                wait(lambda: ratio()>.6)
                assert p.poll() is None
                sp.run(cmd,check=True,timeout=4)
                assert p.wait(timeout=4)==0
                assert not lock.exists() and ratio()==baseline
        finally:
            if p.poll() is None:
                os.killpg(p.pid,signal.SIGKILL)
                p.wait()
    print('PASS: live controller crash, fresh baseline, re-enable, disable and cleanup')


if __name__=='__main__':
    visible(sys.argv[1],'normal',exercise)
