"""From repo root: python3 -B demo/film.py CLIENT. Only records a new synthetic window."""
import json
from pathlib import Path
import select
import subprocess as sp
import sys
import time
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tests'))
from workloads import rex, visible, REX


def film(sid, work, label):
    hd = '720p' in sys.argv[2:]
    if hd:
        sp.run([work/'window',label,'720p'],check=True)
    recorder = work/'recorder'
    raw = work/'take.mov'
    sp.run(['swiftc','-parse-as-library','demo/record.swift','-o',recorder],check=True)
    def call(method, **kw):
        return json.loads(rex('api','call','-s',sid,method,json.dumps(kw)))
    def window():
        v = call('session.view')
        assert v['label']==label
        return next(w for w in v['windows'] if w['window_id']==v['active_window_id'])
    def pane(i, anchor=None, direction='below'):
        flags = ['-b',anchor,'--split='+direction] if anchor else []
        return rex('run','-s',sid,'--shell=none',*flags,'--',sys.executable,'-B',str(Path('demo/pane.py').resolve()),str(i))
    a = pane(0)
    wid = window()['window_id']
    d = pane(3,a,'right')
    if hd:
        g = pane(2,d,'right')
        call('session.resize_pane',direction='horizontal',before_block_id=a,after_block_id=d,ratio=1/3)
        h = pane(6,g)
        i = pane(7,h)
        j = pane(8,i)
        # Avoid opening the controller on a tiny 1/8-height terminal.
        for before, after, ratio in ((g,h,.25),(h,i,1/3)):
            call('session.resize_pane',direction='vertical',before_block_id=before,after_block_id=after,ratio=ratio)
    b = pane(1,a)
    e = pane(4,d)
    f = pane(5,e)
    time.sleep(1)
    def size(x):
        return call('com.superlogical.terminal.size',block_id=x,args={})
    if not size(d).get('owner'):
        sp.run([work/'window',label,'main'],check=True)
        rex('-C',sys.argv[1],'do','session.select','session_id='+sid,'window_id='+wid)
        time.sleep(1)
    cols = [[a,b],[d,e,f]]
    if hd: cols.append([g,h,i,j])
    ids = sum(cols,[])
    def verify():
        w = window()
        assert w['window_id']==wid and len(w['layers'])==1
        assert {x['block_id'] for x in w['layers'][0]['blocks']}==set(ids)
    verify()
    for x in ids:
        assert size(x).get('owner')
        assert 'DEMO' in call('com.superlogical.terminal.format',block_id=x,args={'trim':True})['content']
    params = dict(sid=sid,wid=wid,discover=True,minimum_rows=6,dense_rows=3,seconds=55)
    if hd: params.update(share=.90,minimum_rows=2,dense_rows=2)
    controller = sp.Popen([*REX,'do','-s',sid,'lua/accordion.lua','--args',json.dumps(params),'--fail-fast'],stdout=None)
    changed = False
    take = None
    try:
        def focus(x):
            verify()
            assert controller.poll() is None
            call('session.focus_block',block_id=x)
            time.sleep(1.25)
            col = next(c for c in cols if x in c) if hd else (ids[:2] if x in ids[:2] else ids[2:])
            rows = [size(y)['rows'] for y in col]
            print('rows',rows,flush=True)
            assert rows[col.index(x)]==max(rows) and min(rows)>=(2 if hd else 3 if len(col)>=4 else 6)
        time.sleep(1)
        if hd:
            focus(g)
            focus(d)
        focus(a)
        take = sp.Popen([recorder,label,raw],stdin=sp.PIPE,stdout=sp.PIPE,text=True)
        assert select.select([take.stdout],[],[],10)[0] and take.stdout.readline().strip()=='recording'
        started = time.monotonic()
        time.sleep(.6)
        changed = sp.check_output([recorder,label,'sidebar'],text=True).strip()=='changed'
        print('sidebar hidden by recorder:',changed,flush=True)
        time.sleep(1.2)
        trim = time.monotonic()-started
        time.sleep(.8)
        if hd:
            for x in (b,a,e,f,d,h,i,j,g,b,e,i,a,d,g): focus(x)
        else:
            for x in (b,d,e,a,f): focus(x)
            g = pane(2,f)
            ids.append(g)
            time.sleep(1.5)
            for x in (d,b,e,f,g): focus(x)
            rex('block','close','-s',sid,g)
            ids.pop()
            time.sleep(1.2)
            for x in (e,a): focus(x)
        time.sleep(.6)
        take.communicate('\n',timeout=10)
        assert take.returncode==0
    finally:
        if take and take.poll() is None:
            take.terminate(); take.wait(timeout=5)
        if changed: sp.run([recorder,label,'restore'],check=True)
        controller.terminate();controller.wait(timeout=5)
    dest = Path.home()/'Movies'/time.strftime('Parfocal-%Y%m%d-%H%M%S.mov')
    sp.run(['ffmpeg','-v','error','-n','-ss',str(trim),'-i',raw,'-map','0:v:0','-an',*(['-vf','scale=1280:720:flags=lanczos'] if hd else []),'-c:v','libx264','-crf','16','-preset','veryfast','-pix_fmt','yuv420p','-movflags','+faststart',dest],check=True)
    print(dest,flush=True)

if __name__=='__main__':
    visible(sys.argv[1],'normal' if '720p' in sys.argv[2:] else 'tall',film)
