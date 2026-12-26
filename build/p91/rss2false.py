import sys; sys.argv=["x","report"]; exec(open("build/p91/rss2.py").read().split('if __name__ == "__main__"')[0])
iv=judged(); b=load("J:t400+s3b"); rows=[]; tot=0
for e in EPS:
    k=e["k"]; g=raster(e,iv[k],lambda x:CODE[x[2]])
    for c in civ(b,k):
        a,z=int(c[0]*10),int(c[1]*10); f=(g[a:z]==1).sum()/10; ad=(g[a:z]==2).sum()/10
        if f: rows.append((f,ad,k,c[0],c[1])); tot+=f
rows.sort(reverse=True); print(f"false {tot:.0f} s in {len(rows)} cuts; no ad inside: {sum(r[0] for r in rows if r[1]==0):.0f} s in {sum(r[1]==0 for r in rows)}; around an ad: {sum(r[0] for r in rows if r[1]>0):.0f} s in {sum(r[1]>0 for r in rows)}; top 10 cuts {sum(r[0] for r in rows[:10]):.0f} s")
for f,ad,k,x,y in rows[:22]: print(f"\n{f:.0f} s show, {ad:.0f} s ad [{k[:6]} {x:.0f}-{y:.0f}]", " ".join(l["text"] for l in J[k]["sents"] if l["end"]>x and l["start"]<y)[:420])
