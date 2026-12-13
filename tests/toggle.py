"""Exercise script-local Rex actions without loading the user's config."""
import json
import shutil
import sys
import time
from pathlib import Path
from focus import CHILD, rex
from workloads import visible


def exercise(sid, work, label):
    root = Path('lua').resolve()
    script = work/'action.lua'
    (work/'parfocal').symlink_to(root, target_is_directory=True)
    script.write_text('require("parfocal.action")('+json.dumps(str(root))+','+json.dumps(shutil.which('rex'))+')')
    rex('config','check',str(script))

    def view():
        v = json.loads(rex('api','call','-s',sid,'session.view','{}'))
        assert v['label'] == label
        w, = v['windows']
        return w

    def toggle():
        rex('do','-s',sid,str(script),'--action','parfocal_toggle','--origin','palette')

    def split():
        return view()['layers'][0]['layout']['split']

    def wait(test):
        for _ in range(40):
            if test(): return
            time.sleep(.08)
        raise AssertionError((split(), log.read_text() if log.exists() else 'no log'))

    lock = Path.home()/'Library/Caches/parfocal'/(sid+'-'+view()['window_id'])
    log = lock.with_suffix('.log')
    assert not lock.exists()
    try:
        bottom = rex('split','-s',sid,'--split=below','--ratio=37',*CHILD)
        time.sleep(.65)
        initial = split()
        toggle()
        wait(lambda: split()['ratio'] < .4)
        time.sleep(.4)
        toggle()
        wait(lambda: not lock.exists())
        assert split() == initial
        print('PASS: action enable, discovery, disable and exact restore')
        toggle()
        wait(lambda: split()['ratio'] < .4)
        time.sleep(.5)
        rex('split','-s',sid,'-b',bottom,'--split=below',*CHILD)
        wait(lambda: split()['after']['split']['ratio'] < .45)
        toggle()
        wait(lambda: not lock.exists())
        assert split()['ratio'] == initial['ratio']
        assert split()['after']['split']['ratio'] == .5
        print('PASS: compatible split discovered and restored')
    finally:
        if lock.exists():
            (lock/'stop').touch()
            view()
            time.sleep(.4)
        if not lock.exists(): log.unlink(missing_ok=True)

if __name__ == '__main__':
    visible(sys.argv[1], 'normal', exercise)
