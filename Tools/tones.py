"""Render original notification motifs as mono PCM. No runtime dependency."""
import math, array, wave, pathlib, sys
target = pathlib.Path(sys.argv[1])
target.mkdir(parents=True, exist_ok=True)
sr=32000
tau=2*math.pi
def voice(name, t, f):
    a=t*tau*f
    if name=='drop':
        b=a+tau*.035*f*.62*math.exp(-t/.035)
        return (math.sin(b)+.12*math.sin(2*b))*math.exp(-t*6.7)*min(1,t/.013)
    if name=='piano':
        body=(math.sin(a)+.31*math.sin(2.002*a)+.14*math.sin(3.007*a)+.08*math.sin(4.012*a))
        return (body*.82+.21*math.sin(1.002*a))*math.exp(-t*1.65)*min(1,t/.014)
    if name=='bell':
        return (math.sin(a)+.24*math.sin(2.012*a)*math.exp(-t*3)+.14*math.sin(2.72*a)*math.exp(-t*6)+.12*math.sin(.5*a))*math.exp(-t*4.25)*min(1,t/.004)
    return (math.sin(a)+.26*math.sin(1.501*a)+.15*math.sin(2*a))*math.exp(-t*2.7)*min(1,t/.008)
scores={
 'bell':[(0,83),(.65,86),(1.37,90),(2.34,86),(3.25,81),(3.87,83)],
 'drop':[(0,81),(.49,85),(1.3,88),(1.76,92),(2.64,88),(3.42,85),(4.07,88)],
 'piano':[(0,74),(.04,62),(.48,69),(.99,78),(1.74,81),(2.59,76),(2.63,66),(3.21,73),(3.72,74)],
 'signal':[(0,79),(.33,86),(.88,83),(1.59,79),(1.92,86),(2.47,83),(3.14,81),(3.48,88),(4.03,86)]
}
for name,notes in scores.items():
    for short in [False,True]:
        n=int((2 if short else 5)*sr)
        x=[0.0]*n
        for sec,midi in (notes[:1] if short else notes):
            start=round(sec*sr)
            for j in range(min(n-start,2*sr)):
                x[start+j]+=voice(name,j/sr,440*2**((midi-69)/12))*min(1,(2*sr-j)/1200)
        peak=max(abs(z) for z in x)
        gain={'piano':.82,'bell':.62,'drop':.68,'signal':.81}[name]*32767/peak
        data=array.array('h',(int(z*gain*min(1,(n-i)/(sr*.16))) for i,z in enumerate(x)))
        with wave.open(str(target/(name+('-short' if short else '')+'.wav')),'wb') as out:
            out.setparams((1,2,sr,n,'NONE','NONE'))
            out.writeframes(data.tobytes())
