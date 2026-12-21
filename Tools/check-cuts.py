"""Measure the central 1160 × 390 area of the original simulator recording."""
import itertools
import subprocess
import sys

def measure(path):
    proc = subprocess.Popen([
        'ffmpeg','-v','error','-i',path, '-vf','crop=1160:390:60:140,format=gray',
        '-f','rawvideo','-'],stdout=subprocess.PIPE)
    area = 1160*390
    peaks = []
    for i in range(30*11):
        frame = proc.stdout.read(area)
        if len(frame) != area: break
        if i >= 30*7: peaks.append((i,max(frame)))
    proc.stdout.read()
    if proc.wait() or len(peaks)<110: raise RuntimeError('Missing cut')
    runs = [list(r) for key,r in itertools.groupby(peaks,lambda p:p[1]<=100) if key]
    print(path, "minimum peak",min(p[1] for p in peaks),"runs at or below 100",
          [(r[0][0],r[-1][0]) for r in runs], "longest",max((len(r) for r in runs),default=0))

for name in sys.argv[1:] or ['Docs/Proof/Swap18.mp4','Docs/Proof/Swap25.mp4']:
    measure(name)
