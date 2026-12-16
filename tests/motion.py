"""Opt-in Mac preference test. Captures only the verified disposable window."""
import json
import os
import select
import subprocess as sp
import sys
import time
from pathlib import Path
from focus import rex
from workloads import visible


RECORDER_SOURCE = Path(__file__).resolve().parents[1] / 'demo' / 'record.swift'


def capture_env(work, recorder, label, expected=None):
    # Discovery must not inherit an old same-process window ID. Ask AX and
    # the optional recorder independently before allowing a pinned capture.
    env = os.environ.copy()
    env.pop('PARFOCAL_WINDOW', None)
    env.pop('PARFOCAL_DRAG', None)
    def identify(helper):
        return sp.check_output([helper,label,'id'],env=env,text=True,timeout=8).strip()
    native = identify(work/'window')
    if not native.isdecimal() or int(native) <= 0 or native != identify(recorder):
        raise RuntimeError('Recorder and accessibility window IDs disagree')
    if expected is not None and native != expected:
        raise RuntimeError('Recording window changed')
    return dict(env, PARFOCAL_WINDOW=native)


def exercise(sid, work, label):
    def style():
        return sp.check_output(['defaults','read','com.superlogical.rex','Workspace.animationStyle'],text=True).strip()

    def set_style(value):
        rex('-C',client,'do','client.setting.interface.animation.style','value='+value)
        for _ in range(20):
            time.sleep(.15)
            if style()==value: return
        raise AssertionError((value,style()))

    def api(method, **args):
        return json.loads(rex('api','call','-s',sid,'session.'+method,json.dumps(args)))

    def move(ratio):
        api('resize_pane',before_block_id=top,after_block_id=bottom,direction='vertical',ratio=ratio)

    recorder = work/'record'
    sp.run(['swiftc','-parse-as-library',RECORDER_SOURCE,'-o',recorder],check=True)
    native = capture_env(work, recorder, label)['PARFOCAL_WINDOW']
    flags = ['-s',sid,'--cwd',str(work),'--shell=none']
    paint = '''import signal,time
from pathlib import Path
def draw(*_):
    print('\\033[48;2;230;20;20m\\033[2J\\033[H',end='',flush=True)
    with open('signals','a') as f: print(time.monotonic(),file=f)
signal.signal(signal.SIGWINCH,draw)
draw()
time.sleep(90)'''
    bottom = api('view')['windows'][0]['focused_block_id']
    top = rex('split',*flags,'-b',bottom,'--split=above','--',sys.executable,'-c',paint)
    time.sleep(.7)
    original = style()
    assert original in ('snappy','natural','off')
    try:
        for name in ('snappy','natural','off'):
            set_style(name)
            move(.25)
            time.sleep(.75)
            raw = work/(name+'.mov')
            before = len((work/'signals').read_text().splitlines())
            with sp.Popen([recorder,label,raw],env=capture_env(work, recorder, label, native),stdin=sp.PIPE,stdout=sp.PIPE,text=True) as p:
                try:
                    assert select.select([p.stdout],[],[],7)[0] and p.stdout.readline().strip()=='recording'
                    start = time.monotonic()
                    requests = []
                    time.sleep(.65)
                    for ratio in (.75,.25,.75):
                        requests.append(time.monotonic()-start)
                        move(ratio)
                        time.sleep(.8)
                finally:
                    p.communicate('\n',timeout=8)
            assert p.returncode==0
            count = len((work/'signals').read_text().splitlines())-before
            data = sp.check_output(['ffmpeg','-v','error','-i',raw,'-vf','crop=8:ih:iw*0.6:0,scale=1:360,fps=60','-pix_fmt','rgb24','-f','rawvideo','-'])
            series = [sum(data[j]>150 and data[j+1]<100 for j in range(i,i+1080,3)) for i in range(0,len(data),1080)]
            steps = [(i,y) for i,y in enumerate(series) if not i or abs(y-series[i-1])>2]
            print(name,'WINCH',count,'frame/red height',steps[:35],flush=True)
            # Capture start callback vs video time zero is approximate.
            jumps = [i for i in range(1,len(series)) if abs(series[i]-series[i-1])>100]
            assert len(jumps)==len(requests), jumps
            print('estimated ms to jump', [round((f/60-t)*1000) for f,t in zip(jumps,requests)])
            assert count==3, count
            assert max(series)-min(series)>100 and abs(series[-1]-series[0])>100
    finally:
        set_style(original)


if __name__=='__main__':
    if not RECORDER_SOURCE.is_file():
        raise SystemExit('Motion capture requires the local demo/record.swift helper; it is not shipped.')
    client = sys.argv[1]
    visible(client,'short',exercise)
