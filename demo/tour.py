"""python3 -B demo/tour.py SESSION_LABEL. One Mac window, one temporary Rex workspace."""
import json, os, select, subprocess as sp, sys, tempfile, time
from pathlib import Path
sys.path.insert(0,str(Path('tests').resolve()))
from workloads import rex, REX


def tour(tmp,label):
    if not __debug__:
        raise RuntimeError("Recording requires Python safety checks; do not use -O")
    os.environ.pop('PARFOCAL_WINDOW',None)
    os.environ.pop('PARFOCAL_DRAG',None)
    ui,rec = tmp/'window',tmp/'record'
    for src,out in [('tests/window.swift',ui),('demo/record.swift',rec)]:
        sp.run(['swiftc',*(['-parse-as-library'] if out==rec else []),src,'-o',out],check=True)
    def ax(*args): return sp.check_output([ui,label,*map(str,args)],text=True).strip()
    def tool(cmd): return sp.check_output([rec,label,cmd],text=True).strip()
    def frame(): return list(map(int,ax('frame').split()))
    ax('main')
    native=tool('id')
    os.environ['PARFOCAL_WINDOW']=native
    original=frame(); cx,cy,w,h=original[4:]
    assert w>=1920 and h>=1080
    sid=label
    def api(method,**kw): return json.loads(rex('api','call','-s',sid,'session.'+method,json.dumps(kw)) or '{}')
    base=api('view'); sid=base['session_id']; prev=base['active_window_id']
    assert base['label']==label
    old={x['window_id'] for x in base['windows']}
    beat='--beat' in sys.argv
    empty=beat or '--empty' in sys.argv
    quiet=empty or '--quiet' in sys.argv
    ids=[]; cols=[]; wid=None; changed=False
    points=[]
    if quiet:
        import shutil
        (tmp/'work').mkdir(); (tmp/'agent').mkdir()
        sp.run(['swift','-e','import Cocoa; _ = NSApplication.shared; let image=NSCursor.arrow.image; let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!; try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))',str(tmp/'arrow.png')],check=True)
    def add(anchor=None,direction='below',pct=50,side=False):
        flags=['-b',anchor,'--split='+direction,'--ratio',str(pct)] if anchor else []
        cmd=[sys.executable,'-B',str(Path('demo/pane.py').resolve()),str(len(ids))]
        if quiet:
            flags+=['--cwd',str(tmp/'work'),'--label','Kaiju' if side else 'Pi' if not ids else 'Shell']
            cmd=['/usr/bin/env','ZDOTDIR='+str(tmp/'work'),'PROMPT=%F{cyan}❯%f ','HISTFILE=/dev/null','/bin/zsh','-dfi']
            if empty:
                flags[-1]='Shell'
                flags[-3]='/'
                cmd.insert(1,'HOME='+str(tmp/'work'))
            if not ids and not empty:
                cmd=['/usr/bin/env','-i','PATH='+os.environ['PATH'],'TERM=xterm-256color','LANG=en_US.UTF-8','HOME='+str(tmp),'OPENAI_API_KEY=offline-placeholder','PI_CODING_AGENT_DIR='+str(tmp/'agent'),shutil.which('pi'),'--provider','openai','--model','gpt-4o','--offline','--no-session','--no-tools','--no-extensions','--no-mcp','--no-skills','--no-context-files','--no-prompt-templates','--no-themes']
            if side: cmd=[sys.executable,'-B',str(Path.home()/'Code/kaiju/rex/preview.py'),'--sample']
        x=rex('run','-s',sid,'--shell=none',*flags,'--',*cmd)
        ids.append(x); return x
    def verify():
        v=api('view'); assert v['active_window_id']==wid
        tab=next(t for t in v['windows'] if t['window_id']==wid)
        assert len(tab['layers'])==1 and {b['block_id'] for b in tab['layers'][0]['blocks']}==set(ids)
    def stage(width,height):
        verify(); time.sleep(.6); assert tool('id')==native
        target=[cx-width//2,cy-height//2,width,height]
        ax('frame',*target); time.sleep(.6)
        print('Mac window',native,frame(),flush=True); assert frame()[:4]==target
    def focus(c,k):
        verify(); api('focus_block',block_id=cols[c][k]); time.sleep(.21 if empty else .42)
        for attempt in range(5):
            rows=[json.loads(rex('api','call','-s',sid,'com.superlogical.terminal.size',json.dumps(dict(block_id=x,args={}))))['rows'] for x in cols[c]]
            if rows[k]>max(rows[:k]+rows[k+1:]) and min(rows)>=2: break
            time.sleep(.2)
        print(c+2,k,rows,flush=True); assert rows[k]>max(rows[:k]+rows[k+1:]) and min(rows)>=2
    def shoot(n,seconds,moves):
        opts=dict(sid=sid,wid=wid,discover=True,minimum_rows=3 if n==4 else 2,dense_rows=3 if n==4 else 2,share=.90,seconds=70)
        ctrl=sp.Popen([*REX,'do','-s',sid,'lua/accordion.lua','--args',json.dumps(opts),'--fail-fast'],stdout=None)
        raw=tmp/f'{n}.mov'
        try:
            time.sleep(1)
            for c in reversed(range(n)): focus(c,0)
            verify(); assert tool('id')==native
            with sp.Popen([rec,label,raw],env=dict(os.environ,PARFOCAL_WINDOW=native),stdin=sp.PIPE,stdout=sp.PIPE,text=True) as p:
                try:
                    assert select.select([p.stdout],[],[],7)[0] and p.stdout.readline().strip()=='recording'
                    start=time.monotonic()
                    for t,(c,k) in enumerate(moves,1):
                        time.sleep(max(0,start+seconds*t/(len(moves)+1)-time.monotonic()))
                        if quiet:
                            tab=next(x for x in api('view')['windows'] if x['window_id']==wid)
                            def rect(node):
                                if 'split' not in node: return node['rect'] if node.get('block_id')==cols[c][k] else None
                                return rect(node['split']['before']) or rect(node['split']['after'])
                            x,y,width,height=rect(tab['layers'][0]['layout'])
                            scale=2/3 if n==3 else 1
                            points.append((time.monotonic()-start+(0 if n==3 else 7 if empty else 14),960+1920*scale*(x+.43*width-.5),540+1080*scale*(y+.5*height-.5)))
                        focus(c,k)
                    time.sleep(max(0,start+seconds+.6-time.monotonic()))
                finally: p.communicate('\n',timeout=8)
                assert p.returncode==0
        finally:
            ctrl.terminate();ctrl.wait(timeout=5)
        info=json.loads(sp.check_output(['ffprobe','-v','error','-show_streams','-of','json',raw]))['streams'][0]
        print('raw',info['width'],info['height'],info['duration'],flush=True)
        assert float(info['duration'])>=seconds-.2
    try:
        first=add(); time.sleep(.5)
        v=api('view'); wid,={t['window_id'] for t in v['windows']}-old
        verify(); assert native==tool('id')
        client, = [l.split()[0] for l in rex('client','ls').splitlines() if ' app ' in l]
        rex('-C',client,'do','session.select','session_id='+sid,'window_id='+wid)
        time.sleep(.7); assert native==tool('id')
        changed=tool('sidebar')=='changed'; time.sleep(.5)
        stage(1280,720)
        if beat:
            from beat import build
            return build(tmp,rec,label,native,sid,wid,first,add,verify,api,REX)
        if quiet and not empty: sidebar=add(first,'right',25,True)
        second=add(first,'right',67); third=add(second,'right')
        def stack(top,count):
            col=[top]; cols.append(col)
            for left in range(count,1,-1): col.append(add(col[-1],pct=round(100-100/left)))
        for k,x in enumerate([first,second,third],2): stack(x,k)
        time.sleep(.8)
        shoot(3,7 if empty else 14,[(0,1),(1,1),(1,2),(2,1),(2,2),(2,3),(0,0),(1,0),(2,0)])
        stage(1920,1080)
        # Rebuild only the demo's right stack to split the full column.
        for x in reversed(cols.pop()[1:]):
            rex('block','close','-s',sid,x); ids.remove(x)
        fourth=add(third,'right')
        if quiet and not empty: api('resize_pane',direction='horizontal',before_block_id=fourth,after_block_id=sidebar,ratio=.8)
        for a,b,r in [(first,second,.25),(second,third,1/3)]:
            api('resize_pane',direction='horizontal',before_block_id=a,after_block_id=b,ratio=r)
        stack(third,4); stack(fourth,5); time.sleep(2)
        api('focus_block',block_id=fourth); time.sleep(.6)
        shoot(4,8 if empty else 16,[(3,1),(3,2),(3,3),(3,4),(2,2),(1,1),(0,1),(3,0),(2,0),(1,0),(0,0)])
    finally:
        if wid and wid not in old:
            v=api('view'); t=next(t for t in v['windows'] if t['window_id']==wid)
            if len(t['layers'])==1 and {b['block_id'] for b in t['layers'][0]['blocks']}==set(ids):
                if v['active_window_id']==wid:
                    api('focus_window',window_id=prev)
                    if 'client' in locals(): rex('-C',client,'do','session.select','session_id='+sid,'window_id='+prev)
                api('close_window',window_id=wid)
        if tool('id')==native:
            if changed: tool('restore'); time.sleep(.4)
            ax('frame',*original[:4])
    dest=Path.home()/'Movies'/time.strftime('Parfocal-Tour-%Y%m%d-%H%M%S.mov')
    if quiet:
        from compose import render
        render(tmp,points,dest,empty); print(dest); return
    parts=';'.join(f'[{i}:v]fps=30,scale={width}:-2:flags=lanczos,scale=1920:1080,setsar=1,tpad=stop_mode=clone:stop_duration=1,trim=end_frame={frames},setpts=PTS-STARTPTS[v{i}]' for i,(width,frames) in enumerate([(1280,420),(1920,480)]))
    sp.run(['ffmpeg','-v','error','-n','-i',tmp/'3.mov','-i',tmp/'4.mov','-filter_complex',parts+';[v0][v1]concat=n=2:v=1:a=0','-an','-c:v','libx264','-preset','veryfast','-crf','15','-pix_fmt','yuv420p','-movflags','+faststart',dest],check=True)
    print(dest)

if __name__=='__main__':
    if len(sys.argv) not in (2,3) or (len(sys.argv)==3 and sys.argv[2] not in ('--empty','--quiet','--beat')):
        sys.exit('usage: tour.py SESSION_LABEL [--empty|--quiet|--beat]')
    with tempfile.TemporaryDirectory() as d:
        tour(Path(d),sys.argv[1])
        if '--beat' in sys.argv:
            from beat import render
            render(Path(d))
