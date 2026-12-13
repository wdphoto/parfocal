"""Disposable terminal workload. Write WINCH timestamps outside the PTY."""
import os
import signal
import sys
import time

rate = int(sys.argv[1])
log = os.open('winch', os.O_CREAT | os.O_WRONLY | os.O_APPEND, 0o600)


def record(*_):
    now = time.monotonic_ns()
    width, height = os.get_terminal_size(1)
    os.write(log, f'{now} {width} {height}\n'.encode())


signal.signal(signal.SIGWINCH, record)
record()
start = time.monotonic()
seq = 0
while time.monotonic() - start < 100:
    if os.path.exists('freeze'):
        with open('count', 'w') as f:
            print(seq, file=f)
        time.sleep(15)
        break
    if rate:
        seq += 1
        print(f'PF-{seq:06d}-END', flush=True)
    time.sleep(1 / rate if rate else .02)
