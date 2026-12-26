"""How much of round 1's S3b labels changes on re-joined lines: 200 training episodes, ad probability (cols 1,3; plug = 2) ≥ .5, compared by time (0.1 s)."""
import json, glob, numpy as np
S="/Volumes/Samsung PSSD T9 Media/PodSkipper/"; F="build/p95/flip/"; O=json.load(open(F+"orig.json")); J={e["k"]:e for e in json.load(open(F+"in/rss-episodes.json"))}
new=np.load(F+"out/s3b-rss-logp.npz"); want={e["k"] for e in O}; old={}
for f in glob.glob(S+"p88/labout/**/t6-s3b-*.npz",recursive=True):
    z=np.load(f)
    for k in want & set(z.files): old[k]=z[k]
def r(sents,L):
    p=np.exp(L.astype(np.float64)); p/=p.sum(1,keepdims=True); a=p[:,[1,3]].sum(1)>=.5; g=np.zeros(int(max(s["end"] for s in sents)*10)+2,bool)
    for s,x in zip(sents,a):
        if x: g[int(s["start"]*10):int(s["end"]*10)]=True
    return g
R=[]
for e in O:
    k=e["k"]
    if k not in old or len(old[k])!=len(e["sents"]) : continue
    a=r(e["sents"],old[k]); b=r(J[k]["sents"],new[k]); n=max(len(a),len(b)); a=np.pad(a,(0,n-len(a))); b=np.pad(b,(0,n-len(b))); R.append([a.sum(),b.sum(),(a&b).sum(),(a&~b).sum(),(b&~a).sum(),n])
R=np.array(R)/10; t=R.sum(0); h=t[5]/3600; print("episodes",len(R),"hours",round(h,1)); print("ad s/h broken %.1f rejoined %.1f both %.1f only broken %.1f only rejoined %.1f"%tuple(t[:5]/h))
rng=np.random.default_rng(1); f=lambda i:R[i,3].sum()/R[i,0].sum(); b=[f(rng.integers(0,len(R),len(R))) for _ in range(2000)]
print("share of the broken-text ad seconds that vanish: %.1f %% [%.1f, %.1f]; episodes with ≥ 10 s changed: %.1f %%"%(100*f(np.arange(len(R))),*(100*np.percentile(b,[2.5,97.5])),100*np.mean(R[:,3]+R[:,4]>=10)))
