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
LOCALE = {"en": "en-US", "ja": "ja", "zh-Hans": "zh-Hans", "zh-Hant": "zh-Hant"}
SHOTS = [
 ("home", {"en": "See how much space\nyou can free up", "ja": "空けられる容量が\nひと目でわかる", "zh-Hans": "可释放的空间\n一目了然", "zh-Hant": "可釋放的空間\n一目了然"}),
 ("similar", {"en": "Similar photos grouped,\nbest shot suggested", "ja": "似ている写真をまとめて\nベストな1枚を提案", "zh-Hans": "相似照片自动分组\n推荐最佳一张", "zh-Hant": "相似照片自動分組\n推薦最佳一張"}),
 ("swipe", {"en": "Swipe to keep\nor delete", "ja": "スワイプで\n残す・削除を選ぶ", "zh-Hans": "左右滑动\n保留或删除", "zh-Hant": "左右滑動\n保留或刪除"}),
 ("blurry", {"en": "Find blurry photos\nautomatically", "ja": "ぼやけた写真を\n自動で見つける", "zh-Hans": "自动找出\n模糊照片", "zh-Hant": "自動找出\n模糊照片"}),
 ("videos", {"en": "Spot large videos\ntaking up space", "ja": "容量の大きい動画も\nすぐ見つかる", "zh-Hans": "快速找出\n占空间的大视频", "zh-Hant": "快速找出\n佔空間的大型影片"}),
 ("completion", {"en": "Changed your mind?\nRecover within 30 days", "ja": "削除しても30日間は\n元に戻せて安心", "zh-Hans": "删除后 30 天内\n可随时恢复", "zh-Hant": "刪除後 30 天內\n可隨時復原"}),
]
def background():
    top, bot = (8, 127, 112), (5, 84, 75)
    g = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1); g.putpixel((0, y), tuple(int(a + (b - a) * t) for a, b in zip(top, bot)))
    return g.resize((W, H))
for lang, mk in FONTS.items():
    os.makedirs(f"{OUT}/{LOCALE[lang]}", exist_ok=True)
    for n, (name, caps) in enumerate(SHOTS, 1):
        canvas = background(); d = ImageDraw.Draw(canvas)
        size = 104; text = caps[lang]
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
