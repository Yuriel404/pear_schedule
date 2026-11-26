import re
import os
import requests

BASE = "https://yff.njust.edu.cn/static/js/"
OUT = os.path.dirname(os.path.abspath(__file__))
s = open(os.path.join(OUT, "index.js"), encoding="utf-8", errors="replace").read()
i = s.find("a.p+")
seg = s[i:i + 12000]
pairs = re.findall(r'"([a-zA-Z0-9_~\-]+)":"([a-zA-Z0-9_~\-]+)"', seg)
names, hashes = {}, {}
for a, b in pairs:
    if re.fullmatch(r"[0-9a-f]{8}", b):
        hashes[a] = b
    else:
        names[a] = b

sess = requests.Session()
sess.trust_env = False
sess.headers["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/158.0.0.0 Safari/537.36"
os.makedirs(os.path.join(OUT, "js"), exist_ok=True)
for key, fname in names.items():
    h = hashes.get(key)
    if not h:
        print("MISS", fname)
        continue
    url = f"{BASE}{fname}.{h}.js"
    r = sess.get(url, timeout=60)
    path = os.path.join(OUT, "js", f"{fname}.js")
    open(path, "wb").write(r.content)
    print(r.status_code, len(r.content), f"{fname}.{h}.js")
