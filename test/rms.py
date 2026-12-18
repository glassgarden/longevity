# rms per window of a stereo wav, plus a NaN check: rms.py <wav> <t0,t1> [<t0,t1> ...]
import sys, numpy as np, soundfile as sf
x, sr = sf.read(sys.argv[1])
print(sys.argv[1].split('/')[-1], 'nan', np.isnan(x).any(), 'peak', np.abs(x).max().round(3))
for w in sys.argv[2:]:
    t0, t1 = map(float, w.split(','))
    s = x[int(t0 * sr):int(t1 * sr)]
    print(f'  {t0}-{t1} s rms', np.sqrt((s ** 2).mean(0)).round(4))
