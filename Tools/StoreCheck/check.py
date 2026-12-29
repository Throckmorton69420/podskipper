#!/usr/bin/env python3
"""Reads Apple Podcasts' public pages the way the app does, with Rules/store-rules.json, and lists what the app has no rule for (Pass 96).
Exit code 1 when a page can't be read or something is unknown, so a scheduled run shows up as failed. Needs only Python and curl.
    python3 -I Tools/StoreCheck/check.py [us gb …]"""
import collections, json, pathlib, re, subprocess, sys
ROOT = pathlib.Path(__file__).resolve().parents[2]
RULES = json.loads((ROOT / "Rules/store-rules.json").read_text())
SWIFT = (ROOT / "Services/StorePage.swift").read_text(); TABLE = (ROOT / "Services/StoreRules.swift").read_text()
kinds = re.search(r"enum Kind: String, Codable, CaseIterable, Sendable \{(.*?)\n    \}", SWIFT, re.S)[1]
STYLES = {n.strip() for line in re.findall(r"^\s*case ([^\n/]+)", kinds, re.M) for n in line.split(",")} - {"unknown"}
ITEMS = set(re.findall(r'"(\w+)"', re.search(r"readableItems: Set<String> = \[(.*?)\]", TABLE, re.S)[1]))
SHELVES = STYLES | set(RULES["shelves"])
UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

def page(url):
    html = subprocess.run(["curl", "-sSL", "--compressed", "--max-time", "40", "--retry", "2", "-A", UA, url], capture_output=True).stdout.decode(errors="replace")
    for opener in RULES["openers"]:
        if opener in html:
            try: return json.loads(html.split(opener, 1)[1].split("</script>", 1)[0])["data"][0]["data"]
            except (ValueError, KeyError, IndexError): return None

def main():
    unknown, bad, read = collections.defaultdict(set), [], 0
    for country in sys.argv[1:] or ["us"]:
        site = f"https://podcasts.apple.com/{country}/"; todo = [site + p for p in ("home", "new", "search", "charts")]; seen = set()
        while todo:
            url = todo.pop(0)
            if url in seen: continue
            seen.add(url); p = page(url)
            if not p or not p.get("shelves"): bad.append(url); continue
            read += 1
            for s in p["shelves"]:
                kind = s.get("contentType", "")
                if kind not in SHELVES: unknown[f"section {kind}"].add(url)
                if RULES["shelves"].get(kind) == "omit": continue
                for i in s.get("items") or []:
                    name = i.get("$kind", "")
                    if name not in ITEMS and name not in RULES["items"]: unknown[f"item {name}"].add(url)
                # Search's tiles, then one of each other kind of page
                links = [((i.get("clickAction") or i.get("segue") or {}).get("pageUrl") or "") for i in s.get("items") or []] + [(s.get("seeAllAction") or {}).get("pageUrl") or ""]
                for link in links:
                    if not link.startswith(site) or "/podcast/" in link: continue
                    of = link[len(site):].split("/")[0]
                    if url.endswith("/search") or sum(t[len(site):].split("/")[0] == of for t in [*seen, *todo]) < 3: todo.append(link)
    print(f"{read} pages read")
    for url in bad: print("COULD NOT READ", url)
    for name, urls in sorted(unknown.items()): print("UNKNOWN", name, "on", len(urls), "pages, e.g.", sorted(urls)[0])
    if not bad and not unknown: print("Everything Apple sends has a rule.")
    return 1 if bad or unknown else 0

if __name__ == "__main__": sys.exit(main())
