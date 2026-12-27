#!/usr/bin/env python3
"""サポートとプライバシーのページに、es / pt-BR / ko / de / fr の節を加える(すでにあれば作り直す)。
訳は AppStore/tools/site_l10n/<言語>.txt。1 行 1 項目、番号の順は英語の節の見出しと段落の順と同じ。"""
import re, os
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
LANGS = [("es", "Español"), ("pt-br", "Português"), ("ko", "한국어"), ("de", "Deutsch"), ("fr", "Français")]
HL = {"es": "es", "pt-br": "pt-BR", "ko": "ko", "de": "de", "fr": "fr"}
UNIT = re.compile(r'(<(h2|h3|p|li|a)(?: class="btn"[^>]*)?>)(.*?)(</\2>)')
for page in ("index", "privacy"):
    path = f"{ROOT}/site/{page}.html"
    s = open(path).read()
    s = re.sub(r'<section id="(?:%s)".*?</section>\n\n' % "|".join(l for l, _ in LANGS), "", s, flags=re.S)
    en = re.search(r'<section id="en".*?</section>\n\n', s, re.S).group(0)
    count = len(UNIT.findall(en))
    out = ""
    for lang, _ in LANGS:
        lines = open(f"{ROOT}/tools/site_l10n/{lang}.txt").read().split("=== privacy ===\n")[page == "privacy"].strip().split("\n")
        assert len(lines) == count, (page, lang, len(lines), count)
        it = iter(lines)
        def swap(m):
            t = next(it)
            links = re.findall(r'<a href="[^"]+">', m.group(3))
            assert t.count("[") == len(links), (lang, t)
            for a in links:
                a = a.replace('technologies/partner-sites"', f'technologies/partner-sites?hl={HL[lang]}"').replace('com/privacy"', f'com/privacy?hl={HL[lang]}"')
                t = t.replace("[", a, 1).replace("]", "</a>", 1)
            return m.group(1) + t + m.group(4)
        out += UNIT.sub(swap, en).replace('id="en" lang="en"', f'id="{lang}" lang="{HL[lang]}"')
    s = s.replace("<footer>", out + "<footer>")
    nav = '<a href="#zh-hant">繁體中文</a>'
    s = re.sub(re.escape(nav) + r'(<a href="#[^"]+">[^<]+</a>)*', lambda _: nav + "".join(f'<a href="#{l}">{n}</a>' for l, n in LANGS), s)
    open(path, "w").write(s)
    print(page, count, "項目 ×", len(LANGS))
