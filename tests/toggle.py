"""Test a staged action, or --installed with a minimized floating layer."""
import json
import shutil
import sys
import time
from pathlib import Path
from focus import CHILD, rex
from workloads import visible


def exercise(sid, work, label, installed=False):
    if installed:
        action = ['parfocal_toggle']
    else:
        root = Path('lua').resolve()
        script = work/'action.lua'
        (work/'parfocal').symlink_to(root, target_is_directory=True)
        script.write_text('require("parfocal.action")('+json.dumps(str(root))+','+json.dumps(shutil.which('rex'))+')')
        rex('config','check',str(script))
        action = [str(script),'--action','parfocal_toggle']

    def api(method, **args):
        return json.loads(rex('api','call','-s',sid,'session.'+method,json.dumps(args)))

    def view():
        v = json.loads(rex('api','call','-s',sid,'session.view','{}'))
        assert v['label'] == label
        w, = v['windows']
        return w

    def toggle():
        rex('do','-s',sid,*action,'--origin','palette')

    def split():
        return view()['layers'][0]['layout']['split']

    def wait(test):
        for _ in range(40):
            if test(): return
            time.sleep(.08)
        raise AssertionError((split(), log.read_text() if log.exists() else 'no log'))

    wid = view()['window_id']
    lock = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+wid)
    log = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+wid+'.log')
    assert not lock.exists()
    try:
        top = view()['focused_block_id']
        bottom = rex('split','-s',sid,'--split=below','--ratio=37',*CHILD)
        if installed:
            extra = rex('split','-s',sid,'--split=below',*CHILD)
            api('float_block',block_id=extra,bounds=[.2,.2,.5,.5])
            floating = view()['layers'][1]['layer_id']
            api('set_layer_state',layer_id=floating,state='minimized')
            api('focus_block',block_id=bottom)
        time.sleep(.65)
        initial = split()
        toggle()
        wait(lambda: split()['ratio'] < .4 and lock.exists())
        if installed:
            api('focus_block',block_id=top)
            wait(lambda: split()['ratio'] > .6)
            expanded = split()['ratio']
            api('set_layer_state',layer_id=floating,state='normal')
            api('focus_block',block_id=bottom)
            time.sleep(.55)
            assert split()['ratio']==expanded and lock.exists(), 'visible float must suspend writes'
            api('set_layer_state',layer_id=floating,state='minimized')
            wait(lambda: split()['ratio'] < .4)
        time.sleep(.4)
        toggle()
        wait(lambda: not lock.exists())
        assert split() == initial
        if installed:
            hidden = view()['layers'][1]
            assert hidden['layer_id']==floating and hidden['state']=='minimized'
            assert hidden['layout']['block_id']==extra
            print('PASS: installed action follows both focus directions, leaves minimized float intact')
        print('PASS: action enable, discovery, disable and exact restore')
        toggle()
        wait(lambda: split()['ratio'] < .4 and lock.exists())
        time.sleep(.5)
        rex('split','-s',sid,'-b',bottom,'--split=below',*CHILD)
        wait(lambda: split()['after']['split']['ratio'] < .45)
        journal_file = Path.home()/'Library/Application Support/parfocal'/(sid+'-'+wid+'.json')
        saved = json.loads(journal_file.read_text())['original']
        root_id = split()['split_id']

        def saved_ratio(node):
            if isinstance(node, dict):
                if node.get('split_id') == root_id and 'ratio' in node:
                    return node['ratio']
                for value in node.values():
                    found = saved_ratio(value)
                    if found is not None:
                        return found
            elif isinstance(node, list):
                for value in node:
                    found = saved_ratio(value)
                    if found is not None:
                        return found
            return None

        expected = saved_ratio(saved)
        assert expected is not None
        assert expected in (initial['ratio'], 1/3, 2/3)
        toggle()
        wait(lambda: not lock.exists())
        assert split()['ratio'] == expected
        assert split()['ratio'] in (initial['ratio'], 1/3, 2/3)
        assert split()['after']['split']['ratio'] == .5
        print('PASS: compatible split discovered and restored')
    finally:
        if lock.exists():
            (lock/'stop').touch()
            view()
            time.sleep(.4)
        journal = log.with_suffix('.json')
        if not lock.exists() and not journal.exists():
            log.unlink(missing_ok=True)

if __name__ == '__main__':
    visible(sys.argv[1], 'normal', lambda *args: exercise(*args, installed='--installed' in sys.argv))
