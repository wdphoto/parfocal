"""Opt-in Mac test. Brings a new Rex window to the foreground; never target your work window.

Run: python3 -B tests/presets.py CLIENT --foreground-ok
Requires the installed resize actions and Parfocal, remote control, Accessibility,
and a display with at least 1920×1080 usable points.
"""
import json
import subprocess as sp
import sys
import time
from pathlib import Path

from focus import rex
from workloads import visible


def exercise(sid, work, label):
    ui = work/'window'
    state_dir = Path.home()/'.config/rex/recording-state'

    def saved():
        return {p.name: p.read_bytes() for p in state_dir.glob('*.json')}

    existing = saved()

    def native(*args):
        return sp.check_output([ui,label,*map(str,args)],text=True,timeout=5).strip()

    def frame():
        return tuple(map(int,native('frame').split()))

    def api(method, **args):
        return json.loads(rex('api','call','-s',sid,method,json.dumps(args)))

    def window():
        v = api('session.view')
        assert v['session_id']==sid and v['label']==label
        w, = v['windows']
        assert v['active_window_id']==w['window_id']
        return w

    def split(anchor, direction, ratio='50'):
        return rex('split','-s',sid,'-b',anchor,'--split='+direction,'--ratio='+ratio,
                   '--shell=none','--','/bin/sleep','180')

    def wait(predicate):
        deadline = time.monotonic()+5
        while time.monotonic() < deadline:
            if good := predicate():
                return good
            time.sleep(.07)
        raise AssertionError(f'fixture did not settle: frame={frame()[:4]} layout={layout()}')

    starting = frame()[:4]
    initial = tuple(map(int,native('preset-fixture-frame').split()))
    native('frame',*initial)
    wait(lambda: frame()[:4]==initial)
    cx,cy,available_width,available_height = frame()[4:]
    assert available_width>=1920 and available_height>=1080

    w = window()
    left = w['focused_block_id']
    bar = split(left,'below','18')
    top = split(left,'right')
    bottom = split(top,'below')
    api('session.focus_block',block_id=top)

    def layout():
        layer, = window()['layers']
        assert layer['kind']=='tiled'
        return layer['layout']['split']

    # Let the app finish Autobalance Splits before setting the bar height.
    time.sleep(.55)
    api('session.resize_pane',direction='vertical',before_block_id=left,after_block_id=bar,ratio=.825)
    wait(lambda: layout()['ratio']==.825)
    baseline = layout()
    columns = baseline['before']['split']
    assert baseline['direction']=='vertical' and baseline['after']['block_id']==bar
    assert columns['direction']=='horizontal' and columns['before']['block_id']==left
    stack = columns['after']['split']
    assert stack['before']['block_id']==top and stack['after']['block_id']==bottom
    band_ratio, width_ratio = baseline['ratio'], columns['ratio']

    def snapshot():
        root = layout()
        upper = root['before']['split']
        right = upper['after']['split']
        assert (root['split_id'],root['ratio'])==(baseline['split_id'],band_ratio)
        assert root['after']['block_id']==bar and upper['before']['block_id']==left
        assert (upper['split_id'],upper['ratio'])==(columns['split_id'],width_ratio)
        assert right['split_id']==stack['split_id']
        assert right['before']['block_id']==top and right['after']['block_id']==bottom
        assert window()['focused_block_id']==top
        sizes = [api('com.superlogical.terminal.size',block_id=b,args={}) for b in (left,top,bottom,bar)]
        assert all(s.get('owner')==client for s in sizes)
        return right['ratio'], tuple((s['columns'],s['rows']) for s in sizes)

    lock = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+w['window_id'])
    log = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+w['window_id']+'.log')

    def toggle():
        rex('do','-s',sid,'parfocal_toggle','--origin','palette')

    state_key = None

    def press(which, geometry, active_height=None):
        nonlocal state_key
        title = {1:'Toggle Demo Mode (720p)',2:'Toggle Recording Mode (1080p)'}[which]
        native('preset-ready')
        rex('-C',client,'do','-s',sid,'client.palette.toggle')
        time.sleep(.12)
        native('preset-palette',title)
        wait(lambda: frame()[:4]==geometry)
        time.sleep(.55)  # debounced terminal-size changes, not a paint measurement
        ratio, grids = snapshot()
        assert ratio > .5 and grids[1][1] > grids[2][1] >= 6
        now = saved()
        assert all(now.get(k)==v for k,v in existing.items()), 'pre-existing resize state changed'
        extra = set(now)-set(existing)
        if active_height is None:
            assert not extra, 'restoration left a saved frame behind'
        else:
            key, = extra
            if state_key is not None:
                assert state_key == key, 'preset replaced the native window state key'
            state_key = key
            assert json.loads(now[key])['height']==active_height
        print(f'{title}: frame={geometry} right={ratio:.4f} grids={grids}',flush=True)
        return ratio, grids

    demo = (cx-640,cy-360,1280,720)
    recording = (cx-960,cy-540,1920,1080)
    try:
        assert not lock.exists()
        toggle()
        wait(lambda: lock.exists() and snapshot()[0]>.5)
        short_ratio, short_grids = press(1,demo,720)
        press(1,initial)
        tall_ratio, tall_grids = press(2,recording,1080)
        press(2,initial)
        assert short_ratio < tall_ratio and all(a[0]<b[0] for a,b in zip(short_grids,tall_grids))
        assert short_grids[-1][1] < tall_grids[-1][1], 'bottom bar did not resize with the window'
        press(1,demo,720)
        press(2,recording,1080)
        ratio_before, grids_before = press(2,initial)

        width_ratio, band_ratio = .57, .72
        api('session.resize_pane',direction='horizontal',before_block_id=left,after_block_id=top,ratio=width_ratio)
        api('session.resize_pane',direction='vertical',before_block_id=left,after_block_id=bar,ratio=band_ratio)
        time.sleep(.7)
        ratio, grids = snapshot()
        assert ratio < ratio_before and grids[0][0] > grids[1][0] and grids[-1][1] > grids_before[-1][1]
        print(f'Manual dividers: bar={1-band_ratio:.2f} left={width_ratio:.2f} right stack={ratio:.4f} grids={grids}')
        toggle()
        wait(lambda: not lock.exists())
        assert snapshot()[0]==stack['ratio'] and saved()==existing
        print('PASS: installed palette actions, both 16:9 presets, cross-preset restore, bar and width reflow')
    except Exception:
        if log.exists():
            print(log.read_text()[-1000:])
        raise
    finally:
        if lock.exists():
            (lock/'stop').touch()
            window()  # wake the test controller, including if a preset failed
            time.sleep(.35)
        if frame()[:4]!=starting:
            native('frame',*starting)
        if state_key and state_key not in existing:
            path = state_dir/state_key
            if path.exists() and json.loads(path.read_bytes())['original']==[list(initial[:2]),list(initial[2:])]:
                path.unlink()  # fixture frame was reset; remove only this test's known state


if __name__=='__main__':
    if len(sys.argv)!=3 or sys.argv[2]!='--foreground-ok':
        sys.exit(__doc__)
    client = sys.argv[1]
    visible(client,'normal',exercise)
