#!/usr/bin/env python3
"""ストアの文字数と、キーワードの無駄(名前やサブタイトルとの重複)を確認する: python3 AppStore/tools/check_metadata.py"""
import os, sys
B = os.path.join(os.path.dirname(__file__), "..", "metadata")
LIMIT = {"name": 30, "subtitle": 30, "keywords": 100, "promotional_text": 170, "description": 4000, "release_notes": 4000}
bad = False
for loc in sorted(os.listdir(B)):
    t = {k: open(f"{B}/{loc}/{k}.txt").read().strip() for k in LIMIT if os.path.exists(f"{B}/{loc}/{k}.txt")}
    kw = t["keywords"].split(",")
    title = (t["name"] + " " + t["subtitle"]).lower()
    issues = [f"{k} {len(v)}/{LIMIT[k]}" for k, v in t.items() if len(v) > LIMIT[k]]
    issues += [f"重複 {w}" for w in {w for w in kw if kw.count(w) > 1}]
    issues += [f"名前と重複 {w}" for w in kw if (w.lower() in title.replace(":", " ").split() if w.isascii() else w in title)]
    issues += [f"空白 {w!r}" for w in kw if w != w.strip() or not w]
    bad |= bool(issues)
    print(loc, *(f"{k}={len(t[k])}" for k in ("name", "subtitle", "keywords")), "OK" if not issues else issues)
sys.exit(bad)
