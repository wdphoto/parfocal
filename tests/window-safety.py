"""Offline fixture ownership and capture tests. No AX, app, or recorder calls."""
import contextlib
import io
import json
import os
import subprocess as sp
from pathlib import Path
from unittest.mock import patch

from fixture_window import fixture
from motion import capture_env


def scenario(mode):
    sessions = {'session:old':'work'}
    sid = 'session:mine'
    operations = []
    attached = False
    native = '42'

    def rex(*args):
        if args[0] == 'new':
            if mode == 'timeout':
                raise RuntimeError('creation timed out')
            if mode == 'reuse':
                return 'session:old'
            sessions[sid] = args[1]
            sessions['session:concurrent'] = 'another project'
            return sid
        if args[0] == 'kill':
            assert args[1] == sid and not attached
            del sessions[sid]
            operations.append('kill')
            return ''
        assert args == ('api','call','-s',sid,'session.list_clients')
        app = {'client_id':'app','info':{'kind':'app'}}
        return json.dumps({'clients':[app] if attached else []})

    def attach(label):
        nonlocal attached
        if mode == 'setup':
            raise RuntimeError('partial setup')
        attached = True

    def ui(label, action, *args):
        nonlocal attached
        if action == 'inventory':
            return ''
        assert sessions[sid] == label and attached
        if action == 'pin' and mode == 'ambiguous':
            raise RuntimeError('ambiguous AX matches')
        if action in ('pin','id'):
            return native
        assert action != 'close'
        operations.append(action)
        if action == 'reset' and mode == 'reset':
            raise RuntimeError('reset failed')
        return '800'

    def detach(label, number):
        nonlocal attached
        assert number == '42'
        if mode not in ('changed','attached'):
            operations.append('detach')
            attached = False

    def exercise(session, label):
        nonlocal native
        assert session == sid and sessions[sid] == label
        if mode == 'changed':
            native = '43'
        if mode == 'exercise':
            raise RuntimeError('failed exercise')

    errors = io.StringIO()
    with contextlib.redirect_stderr(errors):
        try:
            fixture('app', 'short', exercise, rex, sessions.copy, ui, attach, detach)
        except RuntimeError:
            assert mode != 'normal'
        else:
            assert mode == 'normal'
    assert sessions['session:old'] == 'work'
    if mode == 'timeout':
        assert 'Creation unconfirmed: inspect parfocal-' in errors.getvalue()
        return
    if mode != 'reuse':
        assert sessions['session:concurrent'] == 'another project'
    if mode in ('changed','ambiguous','attached'):
        assert sid in sessions and 'Cleanup failed' in errors.getvalue()
        assert operations == {'changed':['short'], 'ambiguous':[], 'attached':['short','reset']}[mode]
    elif mode in ('normal','exercise','reset'):
        assert operations == ['short','reset','detach','kill'] and sid not in sessions
    else:
        assert operations == (['kill'] if mode == 'setup' else [])


for case in ('normal','reuse','setup','ambiguous','changed','exercise','timeout','reset','attached'):
    scenario(case)

with patch.dict(os.environ, PARFOCAL_WINDOW='999', PARFOCAL_DRAG='1'):
    for ax, recorder, allowed in [('42','42',True), ('42','999',False), ('43','43',False), ('42','42\n43',False)]:
        def lookup(command, *, env, **kwargs):
            assert 'PARFOCAL_WINDOW' not in env and 'PARFOCAL_DRAG' not in env
            return ax if command[0].name == 'window' else recorder
        with patch.object(sp, 'check_output', lookup):
            try:
                result = capture_env(Path('/fixture'), Path('record'), 'renamed', '42')
            except RuntimeError:
                assert not allowed
            else:
                assert allowed and result['PARFOCAL_WINDOW'] == '42'
print('PASS: explicit fixture, concurrent session, failed setup, ambiguous/replaced windows and stale capture overrides')
