"""Assemble the local silent viewer from original simulator test recordings."""
from pathlib import Path
import re
from statistics import median
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
proof = root / 'Docs' / 'Proof'
version = '25'


def encode(*args):
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', *map(str, args)], check=True)


def video(name):
    return proof / (name+version+'.mp4')


def duration(file):
    return float(subprocess.check_output(['ffprobe', '-v', 'error', '-show_entries',
        'format=duration', '-of', 'csv=p=0', file]))


def poster(source, time, name):
    encode('-ss', time, '-i', source, '-frames:v', 1, '-q:v', 2, proof/(name+version+'.jpg'))


def trim(source, dest, start, seconds):
    if start < 0 or seconds < 10 or start + seconds > duration(source)+0.04:
        raise ValueError((source, start, seconds))
    encode('-ss', start, '-i', source, '-t', seconds, '-an', '-c:v', 'libx264',
           '-crf', 16, '-pix_fmt', 'yuv420p', '-movflags', '+faststart', dest)


def field(device):
    # The second venue starts at 17.6s on both test clocks. Use this reference
    # rather than the capture start, which varies with the simulator shader cache.
    source = video('Field'+device+'World')
    log = root/'.artifacts'/('cuts'+device+version+'.txt')
    results = (log.read_text() if log.exists() and log.stat().st_mtime >= source.stat().st_mtime
               else subprocess.check_output([sys.executable, root/'Tools/check-phrases.py',
                                             source], text=True))
    delay = float(re.search(r'warmup ([.\d-]+)',results)[1])
    dest = video('Stage'+device)
    start = 1+delay
    if start < 0: raise ValueError('Recording starts too late')
    trim(source, dest, start, min(53.5, duration(source)-start-.1))
    poster(dest, 26.1, 'Stage'+device)
    print(device, 'offset', delay, 'duration', duration(dest))


def marks(src):
    # All 3 test films cut through the same 11 venues with the same text.
    g = ('scale=192:108,format=yuv420p,tblend=all_mode=difference,signalstats,'
         'metadata=mode=print:key=lavfi.signalstats.YAVG:file=-')
    data = subprocess.check_output(['ffmpeg','-loglevel','error','-i',src,
        '-vf',g,'-an','-f','null','-'], text=True)
    return [(float(t),float(v)) for t,v in re.findall(
        r'pts_time:([.\d]+)\s+lavfi.signalstats.YAVG=([.\d]+)', data)]


def offset(src):
    # Vote across all ten changes so even a dark-on-dark cut can be located.
    cues = [5,9,13,16,22,27,30,34,37,42]
    values = marks(src)
    differences = {round(t*30):v for t,v in values}
    def strength(delta):
        return sum(min(18, max(differences.get(t*30+delta+j,0) for j in [-1,0,1]))
                   for t in cues)
    delta = max(range(-51,120),key=strength)
    peaks = [max((v, f-t*30) for f,v in differences.items()
                 if abs(f-t*30-delta)<6)[1] for t in cues]
    print(src.name, 'change offsets in frames', peaks, flush=True)
    if sum(abs(p-delta)<=2 for p in peaks)<6:
        raise ValueError('No common set of cuts')
    return median(peaks)/30


def tour():
    shifts = {name:offset(video(name)) for name in ['Gallery','World','Midnight']}
    starts = {k:v+2 for k,v in shifts.items()}
    seconds = min(42, min(duration(video(n))-starts[n]-.29 for n in starts))
    print('tour', starts, seconds,flush=True)
    for name,start in starts.items():
        trim(video(name), video('Tour'+name), start, seconds)
    encode('-i', video('TourGallery'), '-i', video('TourWorld'), '-filter_complex',
           '[0:v]scale=960:540[g];[1:v]scale=960:540[w];[g][w]hstack=inputs=2:shortest=1[v]',
           '-map','[v]','-c:v','libx264','-crf',17,'-pix_fmt','yuv420p','-an',
           '-movflags','+faststart',video('Pairs'))


if __name__ == '__main__':
    for work in sys.argv[1:] or ['TV','Phone','tour']:
        if work=='tour': tour()
        else: field(work)
