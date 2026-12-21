"""Render three original instrumental sketches with a damped electric piano and soft bass."""
import math, array, wave, pathlib
root = pathlib.Path(__file__).resolve().parents[1] / 'Samples'
rate = 24000
def compose(name, seconds, beat, roots, motif, decay):
    mix = array.array('f', [0]) * (rate * seconds)
    def note(time, midi, gain, tail):
        index = round(time * rate)
        freq = math.tau * 440 * 2**((midi - 69)/12)
        for i in range(min(len(mix)-index, round(rate*tail*5))):
            t = i/rate
            phase = freq*t
            tone = math.sin(phase) + .25*math.sin(2.001*phase) + .1*math.sin(3*phase+math.sin(4*t))
            mix[index+i] += gain * tone * min(1,t/.025) * math.exp(-t/tail)
    for i in range(math.ceil(seconds / beat)):
        t = beat * i
        bass, third = roots[(i//8)%len(roots)]
        if not i%8:
            note(t,bass,.115,decay*1.6)
            for j,p in enumerate((7,12+third,22)):
                note(t+.045*j,bass+p,.033,decay*1.7)
        if motif[i%len(motif)] is not None:
            pitch = motif[i%len(motif)]
            note(t+.04,pitch,.086 if i%2==0 else .061,decay)
            note(t+beat*1.5,pitch,.018,decay)
    with wave.open(str(root/(name+'.wav')), 'wb') as out:
        out.setparams((1,2,rate,0,'NONE',''))
        out.writeframes(array.array('h',(int(29000*math.tanh(v)*min(1,(len(mix)-i)/rate/1.6)) for i,v in enumerate(mix))).tobytes())
compose("01 - After Rain",40,.625,[(38,3),(43,4),(40,3),(45,3)],[69,72,None,76,74,None,72,None,67,71,74,None,69,None,67,None],1.1)
compose("02 - Paper Birds",24,.25,[(41,4),(43,4),(45,3),(40,3)],[72,69,65,None,67,69,None,72,74,71,67,62,None,67,71,None],.29)
compose("03 - Senja",26,.65,[(45,3),(40,3),(38,3),(43,4),(45,3)],[76,None,None,72,71,69,None,None,67,None,64,None,67,71,None,None],1.4)
