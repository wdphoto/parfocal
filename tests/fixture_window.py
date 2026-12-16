"""Ownership checks for opt-in Mac tests. No session-list differencing."""
import json
import sys
import uuid


def exclusive_client(clients, target):
    apps = [c for c in clients if c.get('info', {}).get('kind') != 'cli']
    if len(apps) != 1 or apps[0].get('info', {}).get('kind') != 'app':
        return False
    return target in (apps[0]['client_id'], apps[0]['info'].get('label'))


def fixture(client, height, exercise, rex, sessions, ui, attach, detach):
    """The caller provides a private AX helper and a human attachment step."""
    old = sessions()
    label = 'parfocal-' + uuid.uuid4().hex
    ui(label, 'inventory')
    print('Creating disposable session:', label, flush=True)
    try:
        sid = rex('new', label, '--shell=none', '--', '/bin/sleep', '1800')
    except BaseException:
        print(f'Creation unconfirmed: inspect {label}; no session ID to clean up safely', file=sys.stderr)
        raise
    if not sid.startswith('session:') or sid in old or label in old.values():
        raise RuntimeError(f'Unverified session creation: inspect {label} ({sid})')
    print('Disposable session:', sid, label, flush=True)
    original = native = app_id = None

    def check_session():
        current = sessions()
        if current.get(sid) != label or list(current.values()).count(label) != 1:
            raise RuntimeError(f'Fixture identity changed: inspect {sid} ({label})')
        return json.loads(rex('api', 'call', '-s', sid, 'session.list_clients'))['clients']

    def verify():
        if not exclusive_client(check_session(), app_id) or ui(label, 'id') != native:
            raise RuntimeError(f'Unverified app or window: inspect {sid} ({label})')

    try:
        check_session()
        attach(label)
        connected = check_session()
        if not exclusive_client(connected, client):
            raise RuntimeError('Expected a single attached test client')
        app_id = next(c['client_id'] for c in connected if c['info']['kind'] == 'app')
        native = ui(label, 'pin')
        if not native.isdecimal() or int(native) <= 0:
            raise RuntimeError('Missing native window ID')
        verify()
        if height in ('short', 'tall'):
            original = ui(label, height)
        verify()
        exercise(sid, label)
    finally:
        failed = sys.exc_info()[0] is not None
        reset_error = None
        if original:
            try:
                verify()
                ui(label, 'reset', original)
            except Exception as error:
                reset_error = error
                print(f'Height reset failed: inspect {sid} ({label}): {error}', file=sys.stderr)
        try:
            if native:
                # AX cannot prove that every other tab in this native window
                # belongs to us. A human detaches the fixture, never AXClose.
                detach(label, native)
            if sid in sessions():
                # A failed attachment may have left an unverified app displaying
                # the fixture. Never kill a session out from under that app.
                if any(c.get('info', {}).get('kind') != 'cli' for c in check_session()):
                    raise RuntimeError('fixture still attached')
                rex('kill', sid)
            current = sessions()
            if sid in current or not old.keys() <= current.keys():
                raise RuntimeError('fixture remains or original session IDs changed')
        except Exception as error:
            print(f'Cleanup failed: inspect {sid} ({label}), native={native}: {error}', file=sys.stderr)
            if not failed:
                raise
        if reset_error and not failed:
            raise reset_error
