"""Local synthetic terminal content. No network, shell history or real metrics."""
import math
import os
import signal
import sys
import time

index = int(sys.argv[1])
name, color, metric, unit, base = [
    ('Gateway', '109;225;190', 'Requests', 'req/s', 1832),
    ('Workers', '255;181;110', 'Throughput', 'jobs/s', 364),
    ('Storage', '153;174;255', 'Reads', 'ops/s', 2541),
    ('Edge', '103;211;251', 'Cache hits', '%', 92),
    ('Events', '227;149;239', 'Ingest', 'msg/s', 4820),
    ('Search', '237;207;105', 'Latency', 'ms', 37),
    ('Queue', '114;226;203', 'Dispatch', 'jobs/s', 831),
    ('Cache', '255;155;140', 'Lookups', 'ops/s', 3820),
    ('Sync', '176;167;255', 'Writes', 'ops/s', 760),
    ('Stream', '109;225;190', 'Frames', 'fps', 120),
    ('Index', '237;207;105', 'Documents', 'docs/s', 244),
    ('Relay', '227;149;239', 'Packets', 'pkt/s', 740),
    ('Proxy', '103;211;251', 'Hits', 'req/s', 1830),
    ('Batch', '255;181;110', 'Tasks', 'jobs/s', 320),
][index]
accent = '\033[38;2;' + color + 'm'
reset = '\033[0m'
muted = '\033[38;2;143;155;174m'

def paint(*_):
    cols, rows = os.get_terminal_size()
    width = max(1, cols - 6)
    tick = int(time.monotonic() * 2)
    def sample(n):
        return .5 + .23*math.sin(n*.22+index) + .17*math.cos(n*.47-index) + .08*math.sin(n*1.91)
    def value(n):
        return str(round(base*(.93 + .14*sample(n))))
    graph = [sample(tick-width+1+i) for i in range(width)]
    data = [accent + f'●  0{index+1}   {name.upper()}' + muted + '   /   DEMO',
            '', accent + '\033[1m' + value(tick) + ' ' + unit + reset + muted + '   ' + metric,
            accent + ''.join('▁▂▃▄▅▆▇█'[int(s*8)] for s in graph)]
    if rows >= 10:
        data += ['', muted+'PARFOCAL   /   last 30 seconds', '']
        height = min(9, max(1, rows-12))
        for y in range(height,0,-1):
            data.append(accent + ''.join('█' if s*height >= y else '▄' if s*height >= y-.5 else ' ' for s in graph))
        data += ['', muted + 'TIME        REGION        RATE']
        for n in range(max(0, rows-len(data))):
            t = tick//2-n
            stamp = time.strftime('%H:%M:%S', time.gmtime(t % 86400))
            region = ['us-west','eu-north','ap-east'][(t+index)%3]
            data.append(muted + f'{stamp}    {region:12}  ' + accent + value(2*t)+' '+unit)
    frame = ''.join(f'\033[{y};1H\033[2K  {line}{reset}' for y,line in enumerate(data[:rows],1))
    sys.stdout.write(frame+'\033[J')
    sys.stdout.flush()

print(f'\033]2;Parfocal · {name}\007\033[?1049h\033[?25l\033[?7l',end='')
def resized(*_):
    global dirty
    dirty = True

signal.signal(signal.SIGWINCH, resized)
try:
    while True:
        dirty = False
        paint()
        for _ in range(10):
            if dirty: break
            time.sleep(.05)
except KeyboardInterrupt:
    pass
finally:
    print('\033[?7h\033[?25h\033[?1049l',end='')
