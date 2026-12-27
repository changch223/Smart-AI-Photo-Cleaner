#!/usr/bin/env python3
"""App Store 用スクリーンショット合成: compose_screenshots.py <raw_dir> <out_dir>
raw_dir/<lang>/<screen>.png (1320x2868 のシミュレータ撮影) にキャプションを付けて 6.9 インチ用 PNG を出力する。"""
import sys, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter
RAW, OUT = sys.argv[1], sys.argv[2]
W, H = 1320, 2868
PF = "/System/Library/AssetsV2/com_apple_MobileAsset_Font8/86ba2c91f017a3749571a82f2c6d890ac7ffb2fb.asset/AssetData/PingFang.ttc"
def find(path, family, style, size):
    for i in range(80):
        try: f = ImageFont.truetype(path, size, index=i)
        except Exception: break
        if f.getname() == (family, style): return f
    raise SystemExit(f"font not found: {family} {style}")
FONTS = {
    "en": lambda s: find("/System/Library/Fonts/HelveticaNeue.ttc", "Helvetica Neue", "Bold", s),
    "ja": lambda s: ImageFont.truetype("/System/Library/Fonts/ヒラギノ角ゴシック W7.ttc", s),
    "zh-Hans": lambda s: find(PF, "PingFang SC", "Semibold", s),
    "zh-Hant": lambda s: find(PF, "PingFang TC", "Semibold", s),
}
for _l in ("es", "pt-BR", "de", "fr"): FONTS[_l] = FONTS["en"]
FONTS["ko"] = lambda s: find("/System/Library/Fonts/AppleSDGothicNeo.ttc", "Apple SD Gothic Neo", "Bold", s)
LOCALE = {"es": "es-MX", "pt-BR": "pt-BR", "ko": "ko", "de": "de-DE", "fr": "fr-FR", "en": "en-US", "ja": "ja", "zh-Hans": "zh-Hans", "zh-Hant": "zh-Hant"}
SHOTS = [   # 検索結果に出る最初の 3 枚で「何ができるか、安心か」を伝える
 ("duel", {"en": "Two similar photos?\nKeep the best one", "ja": "似た写真を比べて\nベストの1枚を残す", "zh-Hans": "相似照片两两对比\n留下最好的一张", "zh-Hant": "相似照片兩兩對比\n留下最好的一張", "es": "¿Dos fotos similares?\nQuédate con la mejor", "pt-BR": "Duas fotos parecidas?\nFique com a melhor", "ko": "비슷한 사진 두 장,\n더 좋은 한 장만", "de": "Zwei ähnliche Fotos?\nBehalte das beste", "fr": "Deux photos similaires ?\nGardez la meilleure"}),
 ("home", {"en": "Clean up photos,\nfree up space", "ja": "写真をまとめて整理\n容量も空けられる", "zh-Hans": "整理相册\n释放手机空间", "zh-Hant": "整理相簿\n釋放手機空間", "es": "Limpia tus fotos,\nlibera espacio", "pt-BR": "Limpe suas fotos,\nlibere espaço", "ko": "사진을 정리하고\n저장 공간 확보", "de": "Fotos aufräumen,\nPlatz schaffen", "fr": "Triez vos photos,\nlibérez de l’espace"}),
 ("completion", {"en": "Changed your mind?\nRecover within 30 days", "ja": "削除しても30日間は\n元に戻せて安心", "zh-Hans": "删除后 30 天内\n可随时恢复", "zh-Hant": "刪除後 30 天內\n可隨時復原", "es": "¿Cambiaste de idea?\nRecupéralas en 30 días", "pt-BR": "Mudou de ideia?\nRecupere em até 30 dias", "ko": "삭제해도 30일 동안\n복구할 수 있어요", "de": "Doch behalten?\n30 Tage wiederherstellbar", "fr": "Un regret ? Récupérez-les\npendant 30 jours"}),
 ("reveal", {"en": "Compare your pick\nwith the AI", "ja": "AIのおすすめと\n答え合わせ", "zh-Hans": "看看 AI\n推荐哪一张", "zh-Hant": "看看 AI\n推薦哪一張", "es": "Compara tu elección\ncon la de la IA", "pt-BR": "Compare sua escolha\ncom a da IA", "ko": "AI의 추천과\n비교해 보세요", "de": "Vergleiche deine Wahl\nmit der KI", "fr": "Comparez votre choix\navec l’IA"}),
 ("final", {"en": "Pick your photo\nof the month", "ja": "月の1枚を決める\n決勝戦", "zh-Hans": "选出每月\n最佳照片", "zh-Hant": "選出每月\n最佳照片", "es": "Elige tu foto\ndel mes", "pt-BR": "Escolha sua foto\ndo mês", "ko": "이달의 사진을\n골라보세요", "de": "Wähle dein Foto\ndes Monats", "fr": "Choisissez votre\nphoto du mois"}),
 ("calendar", {"en": "A year of\nyour favorites", "ja": "あなたの1年が\nカレンダーに", "zh-Hans": "一年的最爱\n汇成年历", "zh-Hant": "一年的最愛\n匯成年曆", "es": "Un año de\ntus favoritas", "pt-BR": "Um ano das\nsuas favoritas", "ko": "좋아하는 사진으로\n채우는 한 해", "de": "Ein Jahr voller\nLieblingsfotos", "fr": "Une année de\nphotos préférées"}),
 ("taste", {"en": "It learns your taste,\nonly on your iPhone", "ja": "AIが好みを覚える\n学習はiPhoneの中だけ", "zh-Hans": "逐渐懂你的喜好\n只在 iPhone 上学习", "zh-Hant": "逐漸懂你的喜好\n只在 iPhone 上學習", "es": "Aprende tu gusto,\nsolo en tu iPhone", "pt-BR": "Aprende seu gosto,\nsó no seu iPhone", "ko": "내 취향을 배워요,\niPhone 안에서만", "de": "Lernt deinen Geschmack,\nnur auf deinem iPhone", "fr": "Elle apprend vos goûts,\nsur votre iPhone"}),
 ("themes", {"en": "Dress up\nyour album", "ja": "アルバムを\n着せ替え", "zh-Hans": "给相册\n换个主题", "zh-Hant": "幫相簿\n換個主題", "es": "Dale estilo\na tu álbum", "pt-BR": "Dê um estilo\nao seu álbum", "ko": "앨범을\n꾸며보세요", "de": "Gib deinem Album\neinen neuen Look", "fr": "Personnalisez\nvotre album"}),
]
def background():
    top, bot = (8, 127, 112), (5, 84, 75)
    g = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1); g.putpixel((0, y), tuple(int(a + (b - a) * t) for a, b in zip(top, bot)))
    return g.resize((W, H))
for lang, mk in FONTS.items():
    if sys.argv[3:] and lang not in sys.argv[3:]: continue
    os.makedirs(f"{OUT}/{LOCALE[lang]}", exist_ok=True)
    for n, (name, caps) in enumerate(SHOTS, 1):
        canvas = background(); d = ImageDraw.Draw(canvas)
        size = 132; text = caps[lang]
        while True:
            font = mk(size); box = d.multiline_textbbox((0, 0), text, font=font, spacing=28, align="center")
            if box[2] - box[0] <= W - 140 or size <= 60: break
            size -= 4
        th = box[3] - box[1]
        d.multiline_text(((W - (box[2] - box[0])) / 2 - box[0], 150 + (330 - th) / 2 - box[1]), text, font=font, fill="white", spacing=28, align="center")
        shot = Image.open(f"{RAW}/{lang}/{name}.png").convert("RGB")
        sw = 1010; sh = round(shot.height * sw / shot.width); shot = shot.resize((sw, sh), Image.LANCZOS)
        x, y, r = (W - sw) // 2, 610, 96
        mask = Image.new("L", (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw, sh), r, fill=255)
        sh_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(sh_layer).rounded_rectangle((x, y + 24, x + sw, y + sh + 24), r, fill=(0, 0, 0, 110))
        canvas.paste(Image.alpha_composite(canvas.convert("RGBA"), sh_layer.filter(ImageFilter.GaussianBlur(40))).convert("RGB"))
        ImageDraw.Draw(canvas).rounded_rectangle((x - 10, y - 10, x + sw + 10, y + sh + 10), r + 10, fill=(16, 24, 22))
        canvas.paste(shot, (x, y), mask)
        canvas.save(f"{OUT}/{LOCALE[lang]}/{n:02d}_{name}.png", optimize=True)
print("done")
