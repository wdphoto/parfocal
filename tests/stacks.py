"""Live topology sweep. Only blocks created in a new verified Mac session."""
import json
import shutil
import sys
import time
from pathlib import Path
from focus import rex
from workloads import visible


def exercise(sid, work, label):
    def call(method, **kw):
        return json.loads(rex('api','call','-s',sid,method,json.dumps(kw)))

    def window():
        view = call('session.view')
        assert view['label'] == label
        w, = view['windows']
        assert w['window_id'] == view['active_window_id']
        return w

    def root():
        return window()['layers'][0]['layout']['split']

    def focus(x):
        call('session.focus_block',block_id=x)

    probes = {}
    def split(x, direction='below'):
        directory = work/str(len(probes))
        directory.mkdir()
        block = rex('split','-s',sid,'-b',x,'--split='+direction,'--cwd',str(directory),
                    '--shell=none','--',sys.executable,str(Path('tests/tty_probe.py').resolve()),'0')
        probes[block] = directory/'winch'
        return block

    def tty(ids):
        return [int(probes[x].read_text().split()[-1]) if x in probes and probes[x].exists() else None for x in ids]

    def parts(node, scale=1):
        if 'block_id' in node: return [(node['block_id'],scale)]
        s = node['split']
        assert s['direction']=='vertical'
        return parts(s['before'],scale*s['ratio']) + parts(s['after'],scale*(1-s['ratio']))

    def sizes(ids):
        values = [call('com.superlogical.terminal.size',block_id=x,args={}) for x in ids]
        if not all(v.get('owner') for v in values) or len({v['columns'] for v in values})!=1:
            return []
        return [v['rows'] for v in values]

    w = window()
    a = w['focused_block_id']
    d = split(a,'right')
    cols = [[a,split(a)],[d,split(d)]]
    time.sleep(1)
    initial = root()
    sides = ['before','after']
    lock = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+w['window_id'])
    assert not lock.exists()
    source = Path('lua').resolve()
    (work/'parfocal').symlink_to(source,target_is_directory=True)
    script = work/'action.lua'
    script.write_text('require("parfocal.action")('+json.dumps(str(source))+','+json.dumps(shutil.which('rex'))+')')
    def toggle():
        rex('do','-s',sid,str(script),'--action','parfocal_toggle')

    results = []
    def check(i, untouched, target, phase):
        ids = cols[i]
        end = time.monotonic()+2.4
        while True:
            w = window()
            r = w['layers'][0]['layout']['split']
            assert r['ratio']==initial['ratio'] and r['split_id']==initial['split_id']
            assert r[sides[1-i]]==untouched, ('cross-column write',phase,i)
            assert w['focused_block_id']==target, (phase,'unexpected focus',target,w['focused_block_id'],parts(r[sides[i]]),sizes(ids),tty(ids))
            weights = parts(r[sides[i]])
            assert [x for x,_ in weights]==ids
            share = dict(weights)[target]
            others = [v for x,v in weights if x!=target]
            if max(others)-min(others)<1e-8 and max(others)<share<=.800001:
                time.sleep(.12)
                rows = sizes(ids)
                virtual = sum(rows)+4*len(ids)
                if rows and min(rows)>=(3 if len(ids)>=4 else 6) and rows[ids.index(target)]>max(v for x,v in zip(ids,rows) if x!=target) and all(
                        abs(row+4-weight*virtual)<=(3 if len(ids)>=4 else 2) for row,(_,weight) in zip(rows,weights)):
                    if all(t is None or t==row for row,t in zip(rows,tty(ids))):
                        break
            if time.monotonic()>end:
                log = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+w['window_id']+'.log')
                if log.exists():
                    print(log.read_text()[-600:])
                raise AssertionError((phase,i,len(ids),ids.index(target),[round(v,3) for _,v in weights],sizes(ids),tty(ids),lock.exists()))
            time.sleep(.08)
        results.append((len(ids),round(share,3),rows))
        if phase!='focus': print(phase, list(map(len,cols)),results[-1],flush=True)

    def visit(i,x):
        other = root()[sides[1-i]]
        focus(x)
        check(i,other,x,'focus')

    try:
        toggle()
        check(1,initial['before'],cols[1][-1],'start')
        if 'rapid' in sys.argv[3:]:
            # No settle waits between splits. Compare the final server focus,
            # ordered weights, owned terminal sizes and PTY WINCH samples.
            ids = cols[1]
            for _ in range(3):
                ids.append(split(ids[-1]))
            check(1,initial['before'],ids[-1],'rapid')
            for x in reversed(ids[:-1]): visit(1,x)
            print('PASS: rapid five-pane build and four upward focus transitions',results[-5:])
            return
        for i in (0,1):
            ids = cols[i]
            added = []
            for n in (2,3,4,5,4,3,2):
                if n!=len(ids):
                    other = root()[sides[1-i]]
                    if n>len(ids):
                        anchor = ids[-1] if not i else ids[0]
                        visit(i,anchor)
                        new = split(anchor)
                        ids.insert(ids.index(anchor)+1,new)
                        added.append(new)
                        check(i,other,new,'split')
                    else:
                        x = added.pop()
                        # Rex may return to the last focused pane on close.
                        visit(i,ids[0])
                        visit(i,x)
                        rex('block','close','-s',sid,x)
                        ids.remove(x)
                        target = window()['focused_block_id']
                        if target not in ids:
                            assert target in cols[1-i]
                            print('native close moved focus across columns; refocus survivor')
                            target = ids[0]
                            focus(target)
                        check(i,other,target,'close')
                for x in ids:
                    visit(i,x)
                    visit(1-i,cols[1-i][ids.index(x)%2])
                # Finish on the opposite end after a burst faster than the coalescer.
                other = root()[sides[1-i]]
                script_code = '''for j=1,101 do assert(rex.session.focus_block{
                    block_id=j%2==1 and rex.args.first or rex.args.last}) end'''
                rex('do','-s',sid,'-e',script_code,'first='+ids[0],'last='+ids[-1])
                check(i,other,ids[0],'burst')
            assert not added
        toggle()
        for _ in range(45):
            if not lock.exists(): break
            time.sleep(.05)
        restored = root()
        assert not lock.exists() and restored==initial, ('restore mismatch',lock.exists(),initial,restored)
        print('PASS:',len(results),'checks; exact restoration')
        for n in (2,3,4,5):
            print(n,'panes:',sorted({(s,tuple(sorted(rows,reverse=True))) for count,s,rows in results if count==n}))
    finally:
        if lock.exists():
            (lock/'stop').touch()
            window()
            time.sleep(.35)

def sized(sid, work, label):
    import subprocess as sp
    def frame(*args):
        return list(map(int,sp.check_output([work/'window',label,'frame',*map(str,args)],text=True).split()))
    original = frame()
    cx,cy,w,h = original[4:]
    width,height = {'720p':(1280,720),'1080p':(1920,1080)}[sys.argv[2]]
    assert width<=w and height<=h
    target = [cx-width//2,cy-height//2,width,height]
    try:
        for _ in range(3):
            frame(*target)
            time.sleep(.6)
            actual = frame()[:4]
            if actual==target: break
        assert actual==target,(actual,target)
        exercise(sid,work,label)
    finally:
        frame(*original[:4])


if __name__=='__main__':
    size = sys.argv[2] if len(sys.argv)>2 else 'normal'
    visible(sys.argv[1],size,sized if size in ('720p','1080p') else exercise)
