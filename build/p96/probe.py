import json,re,sys,urllib.request,collections
UA="Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
KN={"showcase","largeLockup","largeChartLockup","episodeChartLockup","episodeHero","showHero","brick","searchLanding","powerswoosh","channelOrdinal","categoryHeader","paragraph"}
IK={"Showcase","LegacyLockup","LegacyEpisodeLockup","ShowHero","Brick","Link","LegacyChannelLockup","CategoryHeader","Paragraph"}
def page(u):
    import subprocess
    q=subprocess.run(["curl","-sSL","--max-time","30","-A",UA,"-w","\n%{url_effective} %{http_code}",u],capture_output=True); h,_,tail=q.stdout.rpartition(b"\n"); fin=tail.decode()
    m=re.search(rb'id="serialized-server-data">(.*?)</script>',h,re.S)
    if not m: return fin,len(h),None
    return fin,len(h),json.loads(m[1])["data"][0]["data"]
def show(u,follow=False,seen={}):
    try: f,n,p=page(u)
    except Exception as e: print("FAIL",u,e); return []
    if p is None: print("NOJSON",u,f,n); return []
    print(f"\n## {u}\n   final={f} bytes={n} title={p.get('title')!r} keys={sorted(p)[:14]}")
    out=[]
    for s in p.get("shelves",[]):
        it=s.get("items") or []; k=collections.Counter(i.get("$kind") for i in it)
        flag=("" if s.get("contentType") in KN else " **UNKNOWN SHELF**")+("" if set(k)<=IK else " **UNKNOWN ITEM**")
        sa=(s.get("seeAllAction") or {}).get("pageUrl")
        print(f"   {s.get('contentType')} | {s.get('title')!r} | {dict(k)} | seeAll={sa}{flag}")
        for i in it:
            c=i.get("clickAction") or i.get("segue") or {}
            out.append((s.get("contentType"),i.get("title") or i.get("accessibilityLabel") or "",c.get("pageUrl")))
        if sa: out.append(("seeAll",s.get("title"),sa))
    return out
new=show("https://podcasts.apple.com/us/new"); s=show("https://podcasts.apple.com/us/search"); show("https://podcasts.apple.com/us/charts"); show("https://podcasts.apple.com/us/home")
json.dump({"new":new,"search":s},open("links.json","w"))
print("\nSEARCH LINKS"); [print("  ",x) for x in s if x[0]!="seeAll"]

import random
cats=[x for x in s if x[2] and x[0]=="searchLanding"]
print("\n==== CATEGORY PAGES",len(cats))
sub=[]
for c in cats: sub+=show(c[2])
print("\n==== NEW subpages")
for u in list(dict.fromkeys(x[2] for x in new if x[2] and "/podcast/" not in x[2]))[:14]: show(u)
print("\n==== CATEGORY See All / subpages")
us=[x[2] for x in sub if x[2] and "/podcast/" not in x[2]]
print(len(us),"links;", collections.Counter(re.sub(r"[0-9]+|\?.*","#",u) for u in us).most_common(25))
for u in list(dict.fromkeys(us))[:12]: show(u)
