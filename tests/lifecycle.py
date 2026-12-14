"""Live Mac lifecycle sweep in one verified disposable session."""
import json
import shutil
import subprocess as sp
import sys
import time
from pathlib import Path
from focus import CHILD, rex
from workloads import visible


def exercise(sid, work, label):
    def api(method, **kw):
        return json.loads(rex('api','call','-s',sid,'session.'+method,json.dumps(kw)))

    def view():
        v = api('view')
        assert v['label'] == label and v['session_id'] == sid
        return v

    def frame(*args):
        return list(map(int,sp.check_output([work/'window', label, 'frame', *map(str,args)], text=True).split()))

    def layout():
        return next(w for w in view()['windows'] if w['window_id']==wid)['layers'][0]['layout']['split']

    def ratios():
        root = layout()
        return tuple(root[k]['split']['ratio'] for k in ('before','after'))

    def wait(predicate):
        for _ in range(40):
            if predicate(): return
            time.sleep(.08)
        raise AssertionError((ratios(),lock.exists(),log.read_text()[-500:] if log.exists() else ''))

    source = Path('lua').resolve()
    (work/'parfocal').symlink_to(source,target_is_directory=True)
    script = work/'action.lua'
    script.write_text('require("parfocal.action")('+json.dumps(str(source))+','+json.dumps(shutil.which('rex'))+')')
    def toggle():
        rex('do','-s',sid,str(script),'--action','parfocal_toggle')

    def split(block, direction='below'):
        return rex('split','-s',sid,'-b',block,'--split='+direction,*CHILD)

    original = frame()
    cx,cy,w,h = original[4:]
    assert w>=1920 and h>=1080
    def stage(width,height):
        target = [cx-width//2,cy-height//2,width,height]
        frame(*target)
        time.sleep(.85)
        assert frame()[:4]==target

    wid = view()['active_window_id']
    lock = Path.home()/'Library/Caches/parfocal'/(sid+'-'+wid)
    log = lock.with_suffix('.log')
    assert not lock.exists()
    try:
        stage(1280,720)
        a = view()['windows'][0]['focused_block_id']
        c = split(a,'right')
        b = split(a)
        d = split(c)
        time.sleep(.75)
        toggle()
        wait(lambda: ratios()[1]<.4)
        api('focus_block',block_id=a)
        wait(lambda: ratios()[0]>.6)
        time.sleep(.5)
        small = ratios()
        stage(1920,1080)
        large = ratios()
        stage(1280,720)
        back = ratios()
        print('720 → 1080 → 720',small,large,back,flush=True)
        assert large[0]>small[0]+.02 and large[1]<small[1]-.02
        assert all(abs(x-y)<.02 for x,y in zip(small,back))
        assert view()['windows'][0]['focused_block_id']==a
        api('resize_pane',direction='vertical',before_block_id=a,after_block_id=b,ratio=.57)
        time.sleep(.5)
        stage(1920,1080)
        assert ratios()[0]==.57 and ratios()[1]<.22
        api('focus_block',block_id=b)
        wait(lambda: abs(ratios()[0]-.43)<1e-6)
        assert ratios()[1]<.22
        for zoom in (True,False):
            api('zoom_block',block_id=b,zoom=zoom)
            time.sleep(.4)
        before = layout()
        rex('run','-s',sid,*CHILD)
        time.sleep(.5)
        assert view()['active_window_id']!=wid and layout()==before
        api('focus_window',window_id=wid)
        time.sleep(.6)
        assert layout()==before
        revision = view()['revision']
        time.sleep(3)
        assert view()['revision']==revision
        toggle()
        wait(lambda: not lock.exists())
        assert ratios()==(.57,.5),ratios()
        print('PASS: independent reflow, manual override, refocus, zoom, tab, idle, restore')
    finally:
        if lock.exists():
            (lock/'stop').touch()
            view()
            time.sleep(.5)
        frame(*original[:4])


if __name__=='__main__':
    visible(sys.argv[1], 'normal', exercise)
