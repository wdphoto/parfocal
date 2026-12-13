"""Window-only matte and illustrated pointer; no desktop or mouse capture."""
import subprocess as sp


def render(tmp,points,dest,fast=False):
    rate=2 if fast else 1
    # Replace the cut with a center-anchored scale ending at the live 1080p shot.
    points=[(0,480,390),*points,(12.92/rate,1595,895),(14/rate,1915,1075),(30/rate,380,280)]
    points.sort()
    def motion(axis):
        expr=str(round(points[0][axis]))
        for i,(at,x,y) in enumerate(points[1:],1):
            value=round(points[i][axis]); delta=value-round(points[i-1][axis])
            length=min(at-points[i-1][0],1.08/rate if at==14/rate else .52/rate)
            expr+=f'+{delta}*(.5-.5*cos(PI*clip((t-{at-length:.4f})/{length:.4f},0,1)))'
        return expr
    graph=("[0:v]fps=30,trim=end_frame=420,setpts=PTS-STARTPTS,"
           "scale=w='1280+2*round(160*(1-cos(PI*clip((t-12.92)/1.08,0,1))))':h=-2:eval=frame,setsar=1[win];"
           "color=c=0x808185:s=1920x1080:r=30:d=14[gray];"
           "[gray][win]overlay=x='(W-w)/2':y='(H-h)/2':eval=frame:shortest=1[a];"
           "[1:v]fps=30,trim=end_frame=480,setpts=PTS-STARTPTS,scale=1920:1080,setsar=1[b];"
           "[a][b]concat=n=2:v=1:a=0[scene];[2:v]scale=-1:33[arrow];"
           f"[scene][arrow]overlay=x='{motion(1)}-4':y='{motion(2)}-3':eval=frame:format=auto,format=yuv420p")
    if fast:
        graph=graph.replace('end_frame=420','end_frame=210').replace('end_frame=480','end_frame=240').replace('d=14[gray]','d=7[gray]').replace('(t-12.92)/1.08','(t-6.46)/0.54')
    sp.run(['ffmpeg','-v','error','-n','-i',tmp/'3.mov','-i',tmp/'4.mov','-i',tmp/'arrow.png','-filter_complex',graph,'-an','-c:v','libx264','-crf','15','-preset','veryfast','-movflags','+faststart',dest],check=True)
