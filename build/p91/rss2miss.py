import sys; sys.argv=["x","report"]; src=open("build/p91/rss2.py").read().split('if __name__ == "__main__"')[0]; exec(src)
iv=judged(); a=load("t400+s3b"); b=load("J:t400+s3b"); rows=[]
for e in EPS:
    k=e["k"]; g=raster(e,iv[k],lambda x:CODE[x[2]]); A=raster(e,civ(a,k),lambda q:1)>0; B=raster(e,civ(b,k),lambda q:1)>0; m=(g==2)&A&~B
    if m.sum(): 
        i=np.flatnonzero(m); runs=np.split(i,np.flatnonzero(np.diff(i)>20)+1); rows+=[(len(r)/10,k,r[0]/10,r[-1]/10) for r in runs]
rows.sort(reverse=True); print("lost ad seconds",sum(r[0] for r in rows),"runs",len(rows),"≥10 s:",sum(r[0]>=10 for r in rows), "seconds in those", sum(r[0] for r in rows if r[0]>=10))
for s,k,x,y in rows[:9]: print(f"\n{s:.0f} s", " ".join(l["text"] for l in J[k]["sents"] if l["end"]>x and l["start"]<y)[:330])
