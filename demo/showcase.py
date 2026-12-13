"""Run from the checkout: python3 -B demo/showcase.py CLIENT. Close the demo window to finish."""
import json
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile
import time

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root/'tests'))
from workloads import sessions, rex


def showcase(client, tmp):
    ui = tmp/'window'
    sp.run(['swiftc', root/'tests/window.swift', '-o',ui],check=True)
    old = sessions()
    rex('-C',client,'do','client.window.new')
    time.sleep(1)
    new = sessions()
    sid, = set(new)-set(old)
    label = new[sid]
    assert label and label not in old.values()
    sp.run([ui,label,'verify'],check=True)
    def call(method, **kw):
        return json.loads(rex('api','call','-s',sid,method,json.dumps(kw)))
    def window():
        v = call('session.view')
        assert v['label']==label
        return next(w for w in v['windows'] if w['window_id']==v['active_window_id'])
    def pane(i, anchor=None, direction='below'):
        args = ['-b',anchor,'--split='+direction] if anchor else []
        return rex('run','-s',sid,'--shell=none',*args,'--',sys.executable,'-B',str(root/'demo/pane.py'),str(i))
    try:
        a = pane(0)
        wid = window()['window_id']
        d = pane(3,a,'right')
        b = pane(1,a)
        c = pane(2,b)
        f = pane(5,d)
        e = pane(4,d)
        time.sleep(1)
        assert window()['window_id']==wid
        if not call('com.superlogical.terminal.size',block_id=e,args={}).get('owner'):
            sp.run([ui,label,'main'],check=True)
            rex('-C',client,'do','session.select','session_id='+sid,'window_id='+wid)
            time.sleep(1)
        print([call('com.superlogical.terminal.size',block_id=x,args={})['rows'] for x in (a,b,c,d,e,f)])
        assert call('com.superlogical.terminal.size',block_id=e,args={}).get('owner')
        (tmp/'parfocal').symlink_to(root/'lua',target_is_directory=True)
        action = tmp/'demo.lua'
        action.write_text('require("parfocal.action")('+json.dumps(str(root/'lua'))+','+json.dumps(shutil.which('rex'))+')')
        rex('do','-s',sid,str(action),'--action','parfocal_toggle')
        time.sleep(1)
        def size(block):
            return call('com.superlogical.terminal.size',block_id=block,args={})['rows']
        for block in (a,f,b,d,c,e,a):
            if window()['window_id']!=wid: break
            call('session.focus_block',block_id=block)
            time.sleep(1.1)
            left,right = [size(x) for x in (a,b,c)],[size(x) for x in (d,e,f)]
            print(label, 'ABCDEF'[[a,b,c,d,e,f].index(block)],left,right,flush=True)
            if block == a and not (left[0]>max(left[1:]) and right[1]>max(right[0],right[2])):
                raise RuntimeError('accordion not active')
        print('Tour finished. Click panes in',label,'or close its demo window to stop.')
    except Exception:
        sp.run([ui,label,'close'])
        time.sleep(.5)
        if sessions().get(sid)==label: rex('kill',sid)
        raise

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as work:
        showcase(sys.argv[1],Path(work))
