"""Interactive, two real Rex apps required. Run with the local Mac client label."""
import json
import shutil
import subprocess as sp
import sys
import time
from pathlib import Path
from focus import rex
from workloads import visible


def exercise(sid, work, label):
    def api(method, **kw):
        return json.loads(rex('api','call','-s',sid,'session.'+method,json.dumps(kw)))

    def window():
        v = api('view')
        assert v['label']==label and v['session_id']==sid
        w, = v['windows']
        return w

    def ratio():
        return window()['layers'][0]['layout']['split']['ratio']

    def apps():
        return {c['client_id'] for c in api('list_clients')['clients'] if c.get('info',{}).get('kind')=='app'}

    def wait(test,seconds=5):
        end = time.monotonic()+seconds
        while not test():
            if time.monotonic()>end: raise TimeoutError('Expected app or layout change did not arrive')
            time.sleep(.15)

    owner, = apps()
    top = window()['focused_block_id']
    wid = window()['window_id']
    rex('split','-s',sid,'--split=below','--shell=none','--','sleep','210')
    time.sleep(.8)
    initial = ratio()
    cmd = ['/bin/sh','lua/toggle.sh',shutil.which('rex'),str(Path('lua').resolve()),sid,wid]
    listener = sp.Popen(cmd)
    try:
        wait(lambda: ratio()<.4)
        baseline = ratio()
        print('Open ONLY the disposable session',label,'on the second app. Do not edit its layout.',flush=True)
        wait(lambda: len(apps())==2,60)
        pair = apps()
        assert len(pair)==2 and owner in pair, 'Expected owner and one guest'
        api('focus_block',block_id=top)
        for _ in range(12):
            time.sleep(.15)
            assert apps()==pair, 'Shared client identities changed'
            assert window()['focused_block_id']==top, 'Shared focus changed'
            assert ratio()==baseline and listener.poll() is None
        print('Leave the test session on the second app now.',flush=True)
        wait(lambda: apps()=={owner},60)
        wait(lambda: ratio()>.6)
        print('PASS: unchanged divider while shared and focus applied on resume')
    finally:
        if listener.poll() is None:
            sp.run(cmd,check=True,timeout=5)
            assert listener.wait(timeout=5)==0
    assert ratio()==initial
    print('PASS: restored original divider; awaiting fixture cleanup', flush=True)


if __name__=='__main__':
    visible(sys.argv[1],'normal',exercise)
    print('PASS: fixture cleanup and original session set verified')
