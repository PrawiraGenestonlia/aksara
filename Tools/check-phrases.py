"""Check continuity at joined words in the field study. No network or user media."""
from pathlib import Path
import re
import subprocess
import sys

def levels(path, crop):
    graph = (f'crop={crop},format=yuv420p,tblend=all_mode=difference,'
             'signalstats,metadata=mode=print:key=lavfi.signalstats.YAVG:file=-')
    raw = subprocess.check_output(['ffmpeg','-loglevel','error','-i',str(path),
                                   '-an','-vf',graph,'-f','null','-'],text=True)
    values = [(float(t),float(v)) for t,v in re.findall(
        r'pts_time:([.\d]+)\s+lavfi.signalstats.YAVG=([.\d]+)',raw)]
    if len(values) < 1500: raise ValueError(f'Incomplete study {path}')
    return values

def measure(path):
    # The harness changes the venue twice at known points in the song clock.
    # Those changes are outside all the lyric joins. Align recordings on the
    # first venue change to account for the simulator and shader warm-up.
    phone = 'Phone' in str(path)
    strip = levels(path,'iw:ih*0.26:0:ih*0.68')
    ink = levels(path,'iw*0.94:ih*0.40:iw*0.03:ih*0.19' if phone else
                  'iw*0.86:ih*0.51:iw*0.07:ih*0.095')
    cut = max((v,t) for t,v in strip if 16.3<t<23.5)[1]
    delay = cut - 17.6
    other = max((v,t) for t,v in strip if abs(t-delay-34.6)<1.0)[1]
    print(f'{path}  warmup {delay:.3f} s  second scene drift {other-delay-34.6:.3f} s')
    for t in [3.70,9.80,13.40,21.30,26.90,30.50,38.20,42.80,46.70,50.30]:
        samples = [(v,time) for time,v in ink if abs(time-delay-t)<0.34]
        peak, at = max(samples)
        edge = max(v for v,time in samples if abs(time-delay-t)<0.060)
        print(f'{t:05.2f} s   seam {edge:5.2f}   peak {peak:5.2f} at {at:05.2f}   '
              f'motion {sum(v for v,_ in samples):5.2f}')

for p in sys.argv[1:] or sorted(Path('Docs/Proof').glob('Field*World25.mp4')):
    measure(p)
