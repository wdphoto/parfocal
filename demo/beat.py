"""22.5-second build. Run via python3 -B demo/tour.py SESSION_LABEL --beat."""
import json, math, select, subprocess as sp, time
from pathlib import Path


def build(tmp,rec,label,native,sid,wid,first,add,verify,api,rex):
    # Two beats per second. Leave the right half intact until the fourth column opens.
    cols=[[first]]
    path=[(0,675,425)]
    import os
    sp.run(['swiftc','demo/drag.swift','-o',tmp/'drag'],check=True)
    opts=dict(sid=sid,wid=wid,discover=True,minimum_rows=3,dense_rows=3,share=.90,seconds=60)
    ctrl=sp.Popen([*rex,'do','-s',sid,'lua/accordion.lua','--args',json.dumps(opts),'--fail-fast'])
    def tab():
        return next(t for t in api('view')['windows'] if t['window_id']==wid)
    def rect(node,block):
        if 'split' not in node: return node['rect'] if node['block_id']==block else None
        return rect(node['split']['before'],block) or rect(node['split']['after'],block)
    def measure(c,block):
        rows=json.loads(sp.check_output([*rex,'do','-s',sid,'-e',
          "local r={}; for i,id in ipairs(rex.args.ids) do local s=assert(rex.call('com.superlogical.terminal.size',{session_id=rex.args.sid,block_id=id,args={}})); r[i]=s.rows end; print('['..table.concat(r,',')..']')",
          '--args',json.dumps(dict(ids=cols[c],sid=sid))],text=True))
        k=cols[c].index(block)
        print('column',c+1,'focus',k+1,'rows',rows,flush=True)
        return tab()['focused_block_id']==block and rows[k]>max(rows[:k]+rows[k+1:])
    def event(at,op,c,arg=0):
        def wait(t): time.sleep(max(0,start+t-time.monotonic()))
        wait(at-.16); verify()
        assert ctrl.poll() is None
        anchor=cols[c][arg if op=='focus' else -1]
        x,y,w,h=rect(tab()['layers'][0]['layout'],anchor)
        scale=2/3 if at<8 else 1
        u=.72 if op=='right' else .53
        v=.73 if op=='down' else .50
        path.append((at,960+1920*scale*(x+u*w-.5),540+1080*scale*(y+v*h-.5)))
        wait(at-.045)
        if op=='right': cols.append([add(anchor,'right',arg)]); return
        if op=='down': block=add(anchor); cols[c].append(block)
        else: block=anchor; api('focus_block',block_id=block)
        wait(at+.24)
        if not measure(c,block):
            wait(at+.42)
            if not measure(c,block):
                raise RuntimeError(f'Focus did not converge in column {c+1} at {at}s')
    try:
        time.sleep(.4); verify()
        with sp.Popen([rec,label,tmp/'build.mov'],env=dict(os.environ,PARFOCAL_DRAG='1'),stdin=sp.PIPE,stdout=sp.PIPE,text=True) as p:
            try:
                assert select.select([p.stdout],[],[],8)[0] and p.stdout.readline().strip()=='recording'
                start=time.monotonic()
                for move in [(1,'right',0,75),(2.5,'right',1,67),(4,'down',0),(5,'down',1),(5.75,'down',1),
                             (6.5,'focus',1,0),(7.25,'focus',1,2)]: event(*move)
                path.extend([(8.25,1595,895),(9.75,1914,1074)])
                time.sleep(max(0,start+8.1-time.monotonic()))
                verify()
                if sp.check_output([rec,label,'id'],text=True).strip()!=native:
                    raise RuntimeError('Physical Rex window changed before drag')
                sp.run([tmp/'drag',native],check=True)
                for move in [(10.5,'right',2,50),(11.5,'down',2),(12.25,'down',2),(13,'down',2),
                             (14,'down',3),(14.75,'down',3),(15.5,'down',3),(16.25,'down',3),
                             (17,'focus',3,3),(17.75,'focus',3,2),(18.5,'focus',3,1),(19.25,'focus',3,0),
                             (20,'focus',2,0),(20.75,'focus',1,0),(21.5,'focus',0,0)]: event(*move)
                time.sleep(max(0,start+23-time.monotonic()))
            finally: p.communicate('\n',timeout=10)
            assert p.returncode==0
    finally:
        ctrl.terminate();ctrl.wait(timeout=6)
    assert list(map(len,cols))==[2,3,4,5]
    (tmp/'beats.json').write_text(json.dumps(path))


def artwork(tmp):
    # A rounded alpha mask removes the rectangular black corners in the H.264 source.
    # Bake the soft ambient and contact shadows once rather than blurring each frame.
    width,height=1280,720
    def distance(x,y):
        return math.hypot(max(0,abs(x-640)-623),max(0,abs(y-360)-343))-17
    def byte(v): return max(0,min(255,round(v)))
    with (tmp/'mask.pgm').open('wb') as f:
        f.write(b'P5\n1280 720\n255\n')
        for y in range(height):
            f.write(bytes(byte(255*(.5-distance(x+.5,y+.5))) for x in range(width)) if min(y,719-y)<18 else b'\xff'*width)
    with (tmp/'matte.ppm').open('wb') as f:
        f.write(b'P6\n1536 976\n255\n')
        for y in range(-128,848):
            row=bytearray()
            for x in range(-128,640):
                d=max(0,distance(x+.5,y-16))
                e=max(0,distance(x+.5,y-4))
                a=1-.30*math.exp(-d*d/2100)-.19*math.exp(-e*e/100)
                row.extend((byte(128*a),byte(129*a),byte(133*a)))
            f.write(row+b''.join(row[i:i+3] for i in range(len(row)-3,-1,-3)))


def render(tmp):
    artwork(tmp)
    keys=json.loads((tmp/'beats.json').read_text())
    # Cosine-timed bowed paths; keep the pointer still for the last few frames of a beat.
    commands=[]
    for frame in range(1350):
        t=frame/60
        x,y=keys[-1][1:]
        for (a,sx,sy),(b,ex,ey) in zip(keys,keys[1:]):
            if t>b: continue
            drag=b==9.75
            dt=b-a if drag else min(b-a-.09,.9)
            u=(1-math.cos(math.pi*max(0,1-(b-t)/dt)))/2
            dx,dy=ex-sx,ey-sy
            bend=0 if drag else .085*math.sin(math.pi*u)
            x=sx+u*dx-bend*dy; y=sy+u*dy+bend*dx
            break
        commands.append(f'{max(0,t-.001):.6f} overlay@cursor x {round(x)-5}, overlay@cursor y {round(y)-4};')
    cmd=tmp/'motion.txt'; cmd.write_text('\n'.join(commands))
    graph=("[0:v]fps=60,tpad=stop_mode=clone:stop_duration=1,trim=end_frame=1350,setpts=PTS-STARTPTS,scale=1920:1080,format=yuv420p[s];"
           "[1:v]scale=1920:1080[alpha];[s][alpha]alphamerge[win];[2:v]scale=2304:1464[matte];"
           "[matte][win]overlay=192:192:shortest=1,"
           "scale=w='1536+2*round(192*(1-cos(PI*clip((t-8.25)/1.5,0,1))))':h=-2:eval=frame,setsar=1[zoom];"
           "color=c=0x808185:s=1920x1080:r=60:d=22.5[gray];[gray][zoom]overlay=(W-w)/2:(H-h)/2:shortest=1,"
           f"sendcmd=f={cmd}[scene];[3:v]scale=-1:40[arrow];"
           "[scene][arrow]overlay@cursor=x=670:y=421:eval=frame,format=yuv420p")
    dest=Path.home()/'Movies'/time.strftime('Parfocal-Drag-%Y%m%d-%H%M%S.mov')
    sp.run(['ffmpeg','-v','error','-n','-i',tmp/'build.mov','-i',tmp/'mask.pgm','-loop','1','-framerate','60','-i',tmp/'matte.ppm','-i',tmp/'arrow.png','-filter_complex',graph,'-t','22.5','-an','-c:v','libx264','-crf','15','-preset','veryfast','-movflags','+faststart',dest],check=True)
    print(dest)
