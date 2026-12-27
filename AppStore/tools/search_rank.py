# 公開のiTunes Search APIで検索順位を見る（目安。App Storeの実順位とは一致しないことがある）
import json,urllib.request,urllib.parse,concurrent.futures as cf,time
T={'jp':['写真 整理','写真整理','写真 削除','類似写真','写真 クリーナー','ストレージ 整理','重複写真','写真 断捨離','ベストショット','スクショ 整理','写真 選ぶ','容量 空ける','カメラロール 整理'],
'us':['photo cleaner','clean up photos','duplicate photos','similar photos','storage cleaner','swipe photo cleaner','photo organizer','best photo picker','delete screenshots','camera roll cleaner'],
'tw':['照片整理','照片清理','相似照片','重複照片','清理空間','相簿整理','刪除照片'],
'cn':['照片清理','相册清理','相似照片','重复照片','清理内存','照片整理'],
'hk':['照片整理','相片整理','相似照片','清理相片'],
'gb':['photo cleaner','duplicate photos','similar photos','storage cleaner','delete screenshots'],
'au':['photo cleaner','duplicate photos','similar photos'],
'mx':['limpiar fotos','fotos similares','fotos duplicadas','liberar espacio'],
'es':['limpiar fotos','borrar fotos','fotos similares','fotos duplicadas'],
'br':['limpar fotos','fotos parecidas','fotos duplicadas','liberar espaço'],
'kr':['사진 정리','비슷한 사진','중복 사진','갤러리 정리'],
'de':['fotos aufräumen','ähnliche fotos','doppelte fotos','fotos löschen'],
'fr':['tri photos','photos similaires','doublons photos','nettoyer photos']}
import sys
if len(sys.argv)>1: T={c:T[c] for c in sys.argv[1:]}  # 国を選ぶ: search_rank.py gb de
def q(a):
    c,t=a
    u='https://itunes.apple.com/search?'+urllib.parse.urlencode(dict(term=t,country=c,entity='software',limit=200))
    for k in range(3):
        try:
            r=json.load(urllib.request.urlopen(u,timeout=20))['results']; break
        except Exception as e: r=None; time.sleep(3)
    if r is None: return c,t,'ERR',[]
    p=next((i+1 for i,x in enumerate(r) if x['trackId']==6749556382),None)
    return c,t,f"{p}/{len(r)}",[(x['trackName'][:34],x.get('userRatingCount',0)) for x in r[:5]]
with cf.ThreadPoolExecutor(3) as e:
    for r in e.map(q,[(c,t) for c in T for t in T[c]]): print(*r,sep=' | ')
