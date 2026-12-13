"""Check real Rex border resolution on throwaway sessions, never the caller's session."""
import json
import time
import uuid
from pathlib import Path

from focus import CHILD, rex


# The Lua side reads the tree and returns a plan only. The Python side owns
# the disposable session and checks IDs and revision before every write.
PLAN = '''
package.path = rex.args.path .. '/?.lua'
local g = require('parfocal.geometry')
local view = assert(rex.session.view{})
local root = view.windows[1].layers[1].layout
local ops = assert(g.plan(root, view.windows[1].focused_block_id))
return {revision=view.revision, count=#ops, ops=ops}
'''


def test(sid, label, n, anchor):
    def call(method, **args):
        return json.loads(rex('api', 'call', '-s', sid, 'session.'+method, json.dumps(args)))

    def snapshot():
        v = call('view')
        assert v['session_id'] == sid and v['label'] == label
        w, = v['windows']
        layer, = w['layers']
        assert layer['kind'] == 'tiled' and not w.get('zoomed_block_id')
        assert not w.get('tiled_zoomed_block_id')
        return v['revision'], w['focused_block_id'], layer['layout']

    def leaves(node, height=1):
        if 'block_id' in node:
            return [(node['block_id'], height)]
        s = node['split']
        assert s['direction'] == 'vertical'
        return (leaves(s['before'], height*s['ratio']) +
                leaves(s['after'], height*(1-s['ratio'])))

    def plan():
        return json.loads(rex('do', '-s', sid, '-e', PLAN, '--args',
                              json.dumps({'path': str(Path('lua').resolve())}), '--json'))

    ids = [snapshot()[1]]
    for i in range(1,n):
        j = 0 if anchor == 'first' else i-1
        block = rex('split', '-s', sid, '-b', ids[j], '--split=below', '--ratio=37', *CHILD)
        ids.insert(j+1, block)
    time.sleep(.25)
    for target in ids:
        call('focus_block', block_id=target)
        revision, focus, original = snapshot()
        assert focus == target
        result = plan()
        assert result['revision'] == revision and 0 < result['count'] <= n-1
        ops = result['ops']
        for sequence, key in [(ops, 'ratio'), (reversed(ops), 'previous')]:
            for op in sequence:
                rev, current, tree = snapshot()
                assert (rev,current) == (revision,target)
                assert [k for k,_ in leaves(tree)] == ids
                assert op['before_block_id'] in ids and op['after_block_id'] in ids
                revision = call('resize_pane', direction='vertical', ratio=op[key],
                                before_block_id=op['before_block_id'],
                                after_block_id=op['after_block_id'])['revision']
            rev, current, tree = snapshot()
            assert (rev,current) == (revision,target)
            assert [k for k,_ in leaves(tree)] == ids
            if key == 'ratio':
                for block,h in leaves(tree):
                    assert abs(h-(.8 if block == target else .2/(n-1))) < 1e-8
                assert plan()['count'] == 0
            else:
                assert tree == original, 'restoration changed the tree'
    print('PASS:', n, 'panes, split', anchor, 'all targets and restores')


def bottom_bar(sid, label):
    def call(method, **args):
        return json.loads(rex('api', 'call', '-s', sid, 'session.' + method, json.dumps(args)))

    def snapshot():
        view = call('view')
        assert view['session_id'] == sid and view['label'] == label
        window, = view['windows']
        layer, = window['layers']
        assert layer['kind'] == 'tiled'
        return view['revision'], window['focused_block_id'], layer['layout']

    left = snapshot()[1]
    bar = rex('split', '-s', sid, '-b', left, '--split=below', '--ratio=18', *CHILD)
    top = rex('split', '-s', sid, '-b', left, '--split=right', *CHILD)
    bottom = rex('split', '-s', sid, '-b', top, '--split=below', *CHILD)
    _, _, original = snapshot()
    outer = original['split']
    columns = outer['before']['split']
    right = columns['after']['split']
    assert outer['direction'] == 'vertical' and outer['after']['block_id'] == bar
    assert columns['direction'] == 'horizontal' and columns['before']['block_id'] == left
    assert right['before']['block_id'] == top and right['after']['block_id'] == bottom
    for target in (top, bottom, bar, left):
        call('focus_block', block_id=target)
        rev, focus, tree = snapshot()
        assert focus == target and tree == original
        plan = json.loads(rex('do', '-s', sid, '-e', PLAN, '--args',
                              json.dumps({'path': str(Path('lua').resolve())}), '--json'))
        assert plan['revision'] == rev
        if target in (bar, left):
            assert plan['count'] == 0
            continue
        assert plan['count'] == 1
        op, = plan['ops']
        assert op['split_id'] == right['split_id']
        assert op['ratio'] == (.8 if target == top else 1-.8)
        for key in ('ratio', 'previous'):
            assert snapshot()[:2] == (rev, target)
            result = call('resize_pane', direction='vertical', before_block_id=top,
                          after_block_id=bottom, ratio=op[key])
            rev, focus, tree = snapshot()
            assert rev == result['revision'] and focus == target
            band = tree['split']
            upper = band['before']['split']
            assert band['ratio'] == outer['ratio'] and band['after'] == outer['after']
            assert upper['ratio'] == columns['ratio'] and upper['before'] == columns['before']
            assert upper['after']['split']['ratio'] == op[key]
        assert tree == original
    print('PASS: Kaiju-style bottom bar, real Rex divider resolution and exact restores')


if __name__ == '__main__':
    fixtures = [(test, (2, 'first')), (test, (3, 'first')), (test, (3, 'last')), (bottom_bar, ())]
    for exercise, args in fixtures:
        label = 'pf-dividers-' + uuid.uuid4().hex
        sid = rex('new', label, *CHILD)
        if not sid.startswith('session:'):
            raise RuntimeError(sid)
        try:
            exercise(sid, label, *args)
        finally:
            rex('kill', sid)
