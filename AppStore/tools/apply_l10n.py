#!/usr/bin/env python3
"""AppStore/tools/l10n/<言語>.txt を、アプリ・ウィジェット・許可画面の文言に反映する。
行の形: キー|文 / W:キー|文(ウィジェット) / I:キー|文(InfoPlist)。英語とキーや書式が違うと知らせ、終了コード 1 を返す。"""
import re, os, json, glob, sys
A, W = "Free Photo CleanUp APP", "BestOneShared"
def read(p): return dict(re.findall(r'^"([^"]+)"\s*=\s*"((?:[^"\\]|\\.)*)";', open(p).read(), re.M))
def spec(s):
    n, out = 0, {}
    for pos, t in re.findall(r"%(?:(\d+)\$)?([d@])", s.replace("%%", "")):
        n += 1; out[int(pos) if pos else n] = t
    return out
app, wid = read(f"{A}/en.lproj/Localizable.strings"), read(f"{W}/en.lproj/Widget.strings")
xc = json.load(open(f"{A}/InfoPlist.xcstrings")); bad = 0
for f in sorted(glob.glob("AppStore/tools/l10n/*.txt")):
    lang = os.path.basename(f)[:-4]; rows = [l.rstrip("\n").split("|", 1) for l in open(f) if l.strip()]
    if lang == "fr":   # 記号の前後は改行しない空白にする
        rows = [[k, re.sub(r" (?=[:;?!»])|(?<=«) ", "\u00a0", v)] for k, v in rows]
    rows = [[k, v.replace("%d %%", "%d\u00a0%%")] for k, v in rows]
    d = dict(rows); assert len(d) == len(rows), f"{lang}: 重複キー"
    a = {k: v for k, v in d.items() if k[1:2] != ":"}
    w = {k[2:]: v for k, v in d.items() if k.startswith("W:")}
    i = {k[2:]: v for k, v in d.items() if k.startswith("I:")}
    for name, src, dst in (("app", app, a), ("widget", wid, w), ("info", dict.fromkeys(xc["strings"], ""), i)):
        if set(src) != set(dst): print(lang, name, "不足", set(src) - set(dst), "余分", set(dst) - set(src)); bad = 1
        for k in set(src) & set(dst):
            if name != "info" and spec(src[k]) != spec(dst[k]): print(lang, k, "書式", src[k], "→", dst[k]); bad = 1
            if '"' in dst[k] or "\\" in dst[k]: print(lang, k, "引用符"); bad = 1
    for folder, table, vals, src in ((A, "Localizable", a, app), (W, "Widget", w, wid)):
        os.makedirs(f"{folder}/{lang}.lproj", exist_ok=True)
        open(f"{folder}/{lang}.lproj/{table}.strings", "w").write(f"/* {table}.strings ({lang}) */\n" + "".join(f'"{k}" = "{vals.get(k, "")}";\n' for k in src))
    for k, v in i.items(): xc["strings"][k]["localizations"][lang] = {"stringUnit": {"state": "translated", "value": v}}
    print(lang, len(a), len(w), len(i))
json.dump(xc, open(f"{A}/InfoPlist.xcstrings", "w"), ensure_ascii=False, indent=2)
sys.exit(bad)
