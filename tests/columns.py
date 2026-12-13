"""Visible 2x3 integration test: python3 -B tests/columns.py CLIENT [short]."""
import json
import subprocess as sp
import sys
import time

from focus import CHILD, REX, rex
from workloads import visible


def exercise(sid, work, label):
    def call(method, **kw):
        return json.loads(rex('api', 'call', '-s', sid, method, json.dumps(kw)))

    def window():
        v = call('session.view')
        w, = v['windows']
        assert v['label'] == label and w['window_id'] == v['active_window_id']
        return w

    def split(anchor, direction):
        return rex('split', '-s', sid, '-b', anchor, '--split='+direction, *CHILD)

    a = window()['focused_block_id']
    d = split(a, 'right')
    b = split(a, 'below')
    c = split(b, 'below')
    f = split(d, 'below')
    e = split(d, 'below')
    columns = [[a,b,c],[d,e,f]]
    time.sleep(1.2)

    def layout():
        root = window()['layers'][0]['layout']['split']
        assert root['direction'] == 'horizontal'
        return root

    def rows(ids):
        values = [call('com.superlogical.terminal.size',block_id=x,args={}) for x in ids]
        assert all(x.get('owner') for x in values)
        return [x['rows'] for x in values]

    def weights(node, weight=1):
        if 'block_id' in node:
            return [(node['block_id'], weight)]
        s = node['split']
        assert s['direction'] == 'vertical'
        return (weights(s['before'],weight*s['ratio']) +
                weights(s['after'],weight*(1-s['ratio'])))

    start = layout()
    print('initial',rows(columns[0]),rows(columns[1]))
    args = dict(sid=sid,wid=window()['window_id'],columns=columns,minimum_rows=6,seconds=8)
    proc = sp.Popen([*REX,'do','-s',sid,'lua/accordion.lua','--args',json.dumps(args),
                     '--fail-fast'],stdout=sp.PIPE,text=True)
    try:
        time.sleep(.35)
        for target in [a,e,b,f,c,d,a,d]:
            before = layout()
            call('session.focus_block',block_id=target)
            time.sleep(.4)
            after = layout()
            assert after['ratio'] == start['ratio'] and after['split_id'] == start['split_id']
            i = int(target in columns[1])
            side,other = ('before','after') if not i else ('after','before')
            assert before[other] == after[other], 'inactive column changed'
            ids = columns[i]
            parts = weights(after[side])
            assert [x for x,_ in parts] == ids
            share = dict(parts)[target]
            actual = rows(ids)
            print('focus','ABCDEF'[(columns[0]+columns[1]).index(target)],round(share,3),actual)
            if min(actual) < 6 or actual.index(max(actual)) != ids.index(target):
                time.sleep(.4)
                actual = rows(ids)
                print('recheck',actual,weights(layout()[side]))
            assert 1/3 < share <= .800001 and min(actual) >= 6
            assert actual.index(max(actual)) == ids.index(target)
            assert all(abs(h-(1-share)/2)<1e-8 for x,h in parts if x != target)
        script = '''for i=1,41 do assert(rex.session.focus_block{
            block_id=i%2==1 and rex.args.b or rex.args.f}) end'''
        rex('do','-s',sid,'-e',script,'b='+b,'f='+f)
        time.sleep(.35)
        assert window()['focused_block_id'] == b
        assert dict(weights(layout()['before']))[b] > 1/3
        settled = layout()
        time.sleep(.25)
        assert layout() == settled
        out = proc.communicate(timeout=9)[0]
        assert proc.returncode == 0 and layout() == start, 'incomplete restoration'
        print(out.splitlines()[-1], 'PASS: independent columns, burst and restore')
    finally:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=3)

    # Edit one of the two left dividers. The managed sibling and both right
    # dividers must still restore; the edited split must retain its new ratio.
    args['seconds'] = 2
    with sp.Popen([*REX,'do','-s',sid,'lua/accordion.lua','--args',json.dumps(args),
                   '--fail-fast'],stdout=sp.PIPE,text=True) as proc:
        time.sleep(.45)
        assert dict(weights(layout()['before']))[b] > 1/3
        call('session.focus_block',block_id=f)
        time.sleep(.4)
        assert dict(weights(layout()['after']))[f] > 1/3
        call('session.resize_pane',before_block_id=b,after_block_id=c,direction='vertical',ratio=.47)
        out = proc.communicate(timeout=4)[0]
        assert proc.returncode == 0, out
    end = layout()
    assert end['after'] == start['after']
    assert end['before']['split']['ratio'] == start['before']['split']['ratio']
    assert end['before']['split']['after']['split']['ratio'] == .47
    print('PASS: selective restore preserves manual edit')


if __name__ == '__main__':
    visible(sys.argv[1],sys.argv[2] if len(sys.argv)>2 else 'normal',exercise)
