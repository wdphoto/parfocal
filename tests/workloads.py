"""Visible Mac-only benchmark. Run from repo root: python3 -B tests/workloads.py CLIENT vim 30"""
import json
import os
import re
import shutil
import statistics
import subprocess as sp
import sys
import tempfile
import time
from pathlib import Path

from focus import REX, rex

MARK = 'PFcursor729'


def sessions():
    return {s['session_id']: s['label'] for s in json.loads(rex('ls','--json'))['sessions']}


def bench(sid, work, app, rate, matrix, client, label, minimum):
    def call(method, **kw):
        return json.loads(rex('api','call','-s',sid,method,json.dumps(kw)))

    def window():
        v = call('session.view')
        return next(w for w in v['windows'] if w['window_id'] == v['active_window_id'])

    def term(block, method, **args):
        return call('com.superlogical.terminal.'+method, block_id=block, args=args)

    def screen(block):
        return term(block,'format',trim=True,unwrap=True)['content']

    flags = ['-s',sid,'--cwd',str(work),'--shell=none']
    top = rex('run',*flags,'--',sys.executable,str(Path('tests/tty_probe.py').resolve()),str(rate))
    if app == 'vim':
        cmd = ['/usr/bin/vim','-Nu','NONE','-i','NONE','-n','-c',f'call setline(1,"{MARK}")']
    else:
        cmd = ['/usr/bin/env','-i','HOME='+str(work),'PATH='+os.environ['PATH'],
               'TERM=xterm-256color','LANG=en_US.UTF-8','PI_CODING_AGENT_DIR='+str(work/'agent'),
               shutil.which('pi'),'--offline','--no-session','--no-tools','--no-extensions',
               '--no-mcp','--no-context-files','--no-skills','--no-prompt-templates','--no-themes']
    bottom = rex('split',*flags,'-b',top,'--split=below','--',*cmd)
    time.sleep(2 if app == 'pi' else .6)
    w = window()
    wid = w['window_id']
    pair = w['layers'][0]['layout']['split']
    assert pair['before']['block_id'] == top and pair['after']['block_id'] == bottom
    if not term(top,'size').get('owner'):
        sp.run([work/'window',label,'main'],check=True)
        rex('-C',client,'do','session.select','session_id='+sid,'window_id='+wid)
        time.sleep(.8)
    assert term(top,'size').get('owner'), ('No Mac renderer',term(top,'size'))
    if app == 'pi':
        # Draft only, no Enter or prompt submission.
        rex('send','-s',sid,'-b',bottom,MARK)
        time.sleep(.35)
    initial = screen(bottom)
    assert MARK in initial, (app,initial[-350:])
    if app == 'pi':
        assert 'pi' in initial.lower(), 'Pi startup screen missing'
    print('baseline',app,rate,[(x['columns'],x['rows']) for x in (term(top,'size'),term(bottom,'size'))],flush=True)

    def signals():
        return [tuple(map(int,l.split())) for l in (work/'winch').read_text().splitlines()]

    sample_start = len(signals())
    if not matrix:
        # Use the production listener, not the timed benchmark fixture.
        def pids():
            return [term(block,'process')['child']['pid'] for block in (top,bottom)]

        original = pids()
        tree = window()['layers'][0]['layout']
        cmd = ['/bin/sh','lua/toggle.sh',shutil.which('rex'),str(Path('lua').resolve()),sid,wid]
        listener = sp.Popen(cmd)
        try:
            time.sleep(.7)
            start = time.monotonic()
            for i in range(60):
                target = (top,bottom)[i%2]
                call('session.focus_block',block_id=target)
                time.sleep(.34)
                a,b = term(top,'size'),term(bottom,'size')
                assert (a['rows']>b['rows']) == (target==top) and min(a['rows'],b['rows'])>=6
                assert MARK in screen(bottom) and listener.poll() is None
                if i%10==9:
                    assert pids()==original
                    for zoom in (True,False):
                        call('session.zoom_block',block_id=bottom,zoom=zoom)
                        time.sleep(.35)
            idle = len(signals())
            time.sleep(3)
            assert len(signals())==idle and pids()==original
            print('soak seconds',round(time.monotonic()-start,1),'60 switches, 6 zoom cycles, stable PIDs and idle')
        finally:
            if listener.poll() is None:
                sp.run(cmd,check=True,timeout=5)
                assert listener.wait(timeout=5)==0
        restored = window()['layers'][0]['layout']
        assert restored==tree, (tree,restored)
    for share,delay,*motion in matrix:
        script_path = 'tests/easing.lua' if motion else 'lua/accordion.lua'
        settle = .37 if motion else .14
        start_count = len(signals())
        before = window()['layers'][0]['layout']['split']['ratio']
        params = dict(sid=sid,wid=wid,top=top,bottom=bottom,seconds=3.2,share=share,delay_ms=delay,minimum_rows=minimum)
        if motion:
            params.update(ms=motion[0],steps=motion[1],spring=motion[1]==10,seconds=6)
        p = sp.Popen([*REX,'do','-s',sid,script_path,'--args',json.dumps(params),'--fail-fast'],
                     stdout=sp.PIPE,stderr=sp.PIPE,text=True)
        try:
            time.sleep(.55 if motion else .25)
            latency, sizes, marks = [], [], []
            for target in [top,bottom]*3:
                start = time.monotonic_ns()
                call('session.focus_block',block_id=target)
                time.sleep(settle)
                changes = [s for s in signals() if s[0] >= start]
                assert changes, ('no WINCH',target,signals()[-3:])
                latency.append(round((changes[-1][0]-start)/1e6,1))
                a,b = term(top,'size'),term(bottom,'size')
                assert (a['columns'],a['rows']) == changes[-1][1:]
                assert (a['rows'] > b['rows']) == (target == top)
                sizes.append((a['rows'],b['rows']))
                marks.append(any(MARK in line for line in screen(bottom).splitlines()[-b['rows']:]))
            # A burst finishes on top, then return focus to the bottom.
            script = '''for i=1,41 do assert(rex.session.focus_block{
                block_id=i%2==1 and rex.args.top or rex.args.bottom}) end'''
            rex('do','-s',sid,'-e',script,'top='+top,'bottom='+bottom)
            time.sleep(max(.16,settle))
            ratio = window()['layers'][0]['layout']['split']['ratio']
            if minimum:
                assert .5 < ratio <= share and min(map(min, sizes)) >= minimum
            else:
                assert abs(ratio-share)<1e-8
            call('session.focus_block',block_id=bottom)
            time.sleep(max(.16,settle))
            assert MARK in screen(bottom) and all(marks), 'TUI marker lost'
            assert sizes == sizes[:2]*3, 'inconsistent terminal heights'
            cpu = sp.check_output(['ps','-p',str(p.pid),'-o','time='],text=True).strip()
            out,err = p.communicate(timeout=4)
            assert p.returncode == 0 and 'restore ' in out,(out,err)
            assert abs(window()['layers'][0]['layout']['split']['ratio']-before)<1e-8
            print(json.dumps(dict(share=share,delay=delay,rows=sizes[:2],ms=latency,
                                  motion=motion,winch=len(signals())-start_count,
                                  median=statistics.median(latency),visible=marks,cpu=cpu,stop=out.splitlines()[-1])),flush=True)
        finally:
            if p.poll() is None:
                p.terminate();p.wait(timeout=3)
    if app == 'pi':
        rex('send','-s',sid,'-b',bottom,'Suffix')
        time.sleep(.2)
        assert MARK+'Suffix' in screen(bottom), 'draft insertion failed'
    (work/'freeze').touch()
    time.sleep(.25)
    count = int((work/'count').read_text())
    lines = [int(x) for x in re.findall(r'PF-(\d+)-END',screen(top))]
    print('stream',len(lines),'of',count,'WINCH',len(signals())-sample_start,'widths',sorted({r[1] for r in signals()[sample_start:]}))
    assert lines == list(range(1,count+1))
    assert len({r[1] for r in signals()[sample_start:]}) == 1, 'unexpected text reflow'


def main(client, app, rate, mode='smoke', height='normal'):
    assert app in ('vim','pi') and 0 <= int(rate) <= 200
    matrix = {'easing':[(.8,12,ms,steps) for ms,steps in [(0,1),(60,3),(100,5),(150,8),(180,10)]],
              'soak':[], 'smoke':[(.8,12)],'adaptive':[(.8,12)],'ratios':[(s,12) for s in (.6,.7,.75,.8,.85,.9)],
              'delays':[(.8,d) for d in (0,8,12,16,25,50)]}[mode]
    minimum = 6 if mode == 'adaptive' else 0
    visible(client, height, lambda sid, work, label: bench(sid,work,app,int(rate),matrix,client,label,minimum))


def visible(client, height, exercise):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        ui = str(work/'window')
        sp.run(['swiftc','tests/window.swift','-o',ui],check=True)
        old = sessions()
        rex('-C',client,'do','client.window.new')
        time.sleep(1)
        now = sessions()
        sid, = set(now)-set(old)
        label = now[sid]
        assert label and label not in old.values()
        sp.run([ui,label,'verify'],check=True)
        original = None
        try:
            if height in ('short', 'tall'):
                original = sp.check_output([ui,label,height],text=True).strip()
            exercise(sid, work, label)
        finally:
            if original:
                sp.run([ui,label,'reset',original],check=True)
            sp.run([ui,label,'close'],check=True)
            time.sleep(.4)
            if sessions().get(sid) == label:
                rex('kill',sid)
            assert sessions() == old


if __name__ == '__main__':
    main(*sys.argv[1:])
