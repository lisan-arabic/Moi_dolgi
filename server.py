"""Сервер веб-приложения «Лови»: находит видео по ссылке и передаёт файл в браузер. Ничего не хранит."""
import asyncio, html, json, os, re, secrets, time
from collections import defaultdict, deque
from urllib.parse import quote, urlparse
from aiohttp import web
from curl_cffi.requests import AsyncSession

ORIGINS = set(filter(None, os.environ.get('ORIGINS', 'https://lisan-arabic.github.io').split(',')))
LINK = re.compile(r'''https?://(?:(?:[\w-]+\.)?(?:instagram\.com|instagr\.am)/(?:(?:[\w.]+/)?(?:p|reel|reels|tv)/[\w-]+|share/[\w/-]+)|youtu\.be/[\w-]{11}|(?:[\w-]+\.)?youtube\.com/(?:watch\?\S*v=[\w-]{11}|shorts/[\w-]{11}|live/[\w-]{11})|(?:vm|vt)\.tiktok\.com/[\w-]+|(?:[\w-]+\.)?tiktok\.com/(?:@[^/\s]*/(?:video|photo)/\d+|(?:v|embed|embed/v2|share/video)/\d+|t/[\w-]+))[^\s"'<>]*''', re.I)
# Файлы берём только с этих адресов: сервер нельзя использовать для чужих запросов
CDN = re.compile(r'(^|\.)(tiktok\.com|tiktokcdn\.com|tiktokcdn-us\.com|tiktokcdn-eu\.com|tiktokv\.com|tiktokv\.us|cdninstagram\.com|fbcdn\.net|googlevideo\.com|ibytedtos\.com|byteoversea\.com)$')
MAX = 300 << 20
files, hits, busy = {}, defaultdict(deque), asyncio.Semaphore(4)


class Fail(Exception): pass
def on(url, *names): h = (urlparse(url).hostname or '').lower(); return any(h == n or h.endswith('.' + n) for n in names)
def walk(o, hit, d=0):
    if d > 40 or not isinstance(o, (dict, list)): return None
    if isinstance(o, dict) and hit(o): return o
    for v in (o.values() if isinstance(o, dict) else o):
        r = walk(v, hit, d + 1)
        if r: return r


def keep(url, session, referer, ext):
    if url.startswith('//'): url = 'https:' + url
    if urlparse(url).scheme != 'https' or not CDN.search((urlparse(url).hostname or '').lower()): raise Fail('Не удалось найти файл')
    now = time.time()
    for k in [k for k, v in files.items() if v['until'] < now]: files.pop(k)
    if len(files) > 3000: files.pop(next(iter(files)))
    t = secrets.token_urlsafe(18); files[t] = dict(url=url, cookies=session, referer=referer, ext=ext, until=now + 1800); return t


async def tiktok(s, url):
    r = await s.get(url, allow_redirects=True); m = re.search(r'/(?:video|photo|v|embed)/(?:v2/)?(\d+)', str(r.url))
    if not m: raise Fail('TikTok не открыл ролик: он удалён или ссылка не работает. Скопируйте её заново')
    vid, item, code = m[1], None, 0
    for n in range(3):
        page = r.text if n == 0 and '/photo/' not in str(r.url) else (await s.get('https://www.tiktok.com/@/video/' + vid)).text
        j = re.search(r'__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)</script>', page)
        if j:
            sc = json.loads(j[1]).get('__DEFAULT_SCOPE__', {}); d = sc.get('webapp.video-detail') or sc.get('webapp.reflow.video.detail') or {}
            item, code = (d.get('itemInfo') or {}).get('itemStruct'), d.get('statusCode') or 0
            if item or code: break
        await asyncio.sleep(1 + n)
    if not item: raise Fail('Ролик удалён, закрыт или недоступен' if code else 'TikTok не отдал страницу. Попробуйте ещё раз через минуту')
    ck = dict(s.cookies.get_dict()); ref = 'https://www.tiktok.com/'; v = item.get('video') or {}; a = item.get('author') or {}
    title = (item.get('desc') or '').split('\n')[0].strip()[:120]; who = a.get('uniqueId', '') if isinstance(a, dict) else str(a)
    pics = [x['imageURL']['urlList'][0] for x in (item.get('imagePost') or {}).get('images') or [] if (x.get('imageURL') or {}).get('urlList')]
    if pics: return [dict(title=title, author=who, kind='photo', q='Фото', file=keep(u, ck, ref, 'jpg')) for u in pics]
    best = None
    for b in v.get('bitrateInfo') or []:
        p = b.get('PlayAddr') or {}; c = str(b.get('CodecType', '')).lower() + str(p.get('UrlKey', '')).lower()
        if re.search('bytevc2|h266|vvc', c): continue
        us = [u for u in p.get('UrlList') or [] if urlparse(u).hostname != 'www.tiktok.com' and '/media-video-hvc1/' not in u]
        if not us: continue
        q = min(int(p.get('Width') or 0), int(p.get('Height') or 0)); k = (q, 'h264' in c, int(b.get('Bitrate') or 0))
        if not best or k > best[0]: best = (k, us[0], q, int(p.get('DataSize') or 0))
    if not best and v.get('playAddr'): best = ((), v['playAddr'], min(v.get('width') or 0, v.get('height') or 0), 0)
    if not best: raise Fail('По этой ссылке нет видео')
    return [dict(title=title, author=who, kind='video', q=f'{best[2]}p' if best[2] else 'Видео', size=best[3], file=keep(best[1], ck, ref, 'mp4'))]


AB = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'
async def insta(s, url):
    r = await s.get(url, allow_redirects=True, headers={'Sec-Fetch-Mode': 'navigate', 'Sec-Fetch-Dest': 'document', 'Sec-Fetch-Site': 'none'})
    m = re.search(r'/(?:p|reel|reels|tv)/([\w-]+)', urlparse(str(r.url)).path) or re.search(r'/(?:p|reel|reels|tv)/([\w-]+)', url)
    if not m: raise Fail('Instagram не открыл эту ссылку')
    code, media = m[1], None; hit = lambda o: (o.get('code') == code or o.get('shortcode') == code) and any(o.get(k) for k in ('video_versions', 'carousel_media', 'video_url', 'edge_sidecar_to_children', 'image_versions2', 'display_url'))
    pages = [r.text]
    if '/accounts/login' in str(r.url): pages = []
    for n in range(2):
        for t in pages:
            for x in re.findall(r'<script type="application/json"[^>]*>([\s\S]*?)</script>', t):
                if code in x and re.search('video_versions|carousel_media|video_url|image_versions2|display_url', x):
                    try: media = walk(json.loads(x), hit)
                    except ValueError: pass
                if media: break
            if media: break
        if media or n: break
        pages = [(await s.get(f'https://www.instagram.com/{p}/{code}/')).text for p in ('reel', 'p')]
    if not media: return await ytdlp(url)
    kids = media.get('carousel_media') or [e['node'] for e in (media.get('edge_sidecar_to_children') or {}).get('edges', [])] or [media]
    cap = media.get('caption'); title = ((cap or {}).get('text') if isinstance(cap, dict) else '') or ''; who = ((media.get('user') or media.get('owner') or {}).get('username')) or ''
    out, ref = [], 'https://www.instagram.com/'
    for k in kids[:20]:
        vs = [x for x in k.get('video_versions') or [] if x.get('url')]; base = dict(title=title.split('\n')[0].strip()[:120], author=who)
        if vs or k.get('video_url'):
            b = max(vs, key=lambda x: (x.get('width') or 0) * (x.get('height') or 0)) if vs else dict(url=k['video_url'], **(k.get('dimensions') or {})); q = min(b.get('width') or 0, b.get('height') or 0)
            out.append(dict(base, kind='video', q=f'{q}p' if q else 'Видео', file=keep(b['url'], {}, ref, 'mp4')))
        else:
            c = (k.get('image_versions2') or {}).get('candidates') or []; u = max(c, key=lambda x: (x.get('width') or 0) * (x.get('height') or 0))['url'] if c else k.get('display_url')
            if u: out.append(dict(base, kind='photo', q='Фото', file=keep(u, {}, ref, 'jpg')))
    if not out: raise Fail('По этой ссылке нет видео или фото')
    return out


async def ytdlp(url):
    """Запасной путь и YouTube: только готовые файлы со звуком."""
    code = ("import sys,json,yt_dlp;y=yt_dlp.YoutubeDL({'quiet':True,'no_warnings':True,'noplaylist':True,'socket_timeout':20,'cachedir':False,'format':'b[ext=mp4][protocol^=http]/b[protocol^=http]'});"
            "i=y.extract_info(sys.argv[1],download=False);i=(i.get('entries') or [i])[0];print(json.dumps({k:i.get(k) for k in('title','uploader','url','width','height','ext','filesize','filesize_approx')}))")
    p = await asyncio.create_subprocess_exec(os.sys.executable, '-c', code, url, stdout=-1, stderr=-1)
    try: o, e = await asyncio.wait_for(p.communicate(), 75)
    except asyncio.TimeoutError: p.kill(); raise Fail('Сайт долго не отвечает. Попробуйте ещё раз')
    if p.returncode:
        e = e.decode('utf8', 'replace'); print('yt-dlp', e[-400:], flush=True)
        if on(url, 'youtube.com', 'youtu.be'): raise Fail('YouTube не отдаёт видео этому серверу. На Android «Лови» скачивает и с YouTube')
        if 'login' in e.lower() or 'empty media' in e.lower(): raise Fail('Instagram просит войти, чтобы показать этот пост')
        raise Fail('Не получилось найти видео по этой ссылке')
    i = json.loads(o); q = min(i.get('width') or 0, i.get('height') or 0)
    ref = 'https://www.instagram.com/' if on(url, 'instagram.com', 'instagr.am') else 'https://www.youtube.com/'
    return [dict(title=(i.get('title') or '')[:120], author=i.get('uploader') or '', kind='video', q=f'{q}p' if q else 'Видео', size=i.get('filesize') or 0, file=keep(i['url'], {}, ref, 'mp4'))]


def client(r): return (r.headers.get('X-Forwarded-For') or r.remote or '').split(',')[0].strip()
async def find(r):
    q = hits[client(r)]; now = time.time()
    while q and q[0] < now - 600: q.popleft()
    if len(q) >= 30: return web.json_response(dict(ok=False, error='Слишком много ссылок подряд. Подождите несколько минут'), status=429)
    q.append(now)
    if len(hits) > 5000: hits.clear()
    try: m = LINK.search(str((await r.json()).get('url', ''))[:4000])
    except Exception: m = None
    if not m: return web.json_response(dict(ok=False, error='Это не ссылка на видео из TikTok или Instagram'), status=400)
    url = re.sub(r'^http:', 'https:', re.sub(r'[)\].,;!]+$', '', html.unescape(m[0])), flags=re.I)
    try:
        async with busy, AsyncSession(impersonate='safari', timeout=25, headers={'Accept-Language': 'en-US,en;q=0.9,ru;q=0.8'}) as s:
            items = await (tiktok(s, url) if on(url, 'tiktok.com') else insta(s, url) if on(url, 'instagram.com', 'instagr.am') else ytdlp(url))
        return web.json_response(dict(ok=True, items=items))
    except Fail as e: return web.json_response(dict(ok=False, error=str(e)))
    except Exception as e: print('find', type(e).__name__, e, flush=True); return web.json_response(dict(ok=False, error='Сайт не ответил. Попробуйте ещё раз'))


async def file(r):
    f = files.get(r.match_info['t'])
    if not f or f['until'] < time.time(): return web.Response(status=410, text='Ссылка устарела')
    async with AsyncSession(impersonate='safari', timeout=300) as s:
        u = await s.get(f['url'], stream=True, headers={'Referer': f['referer'], 'Accept': '*/*'}, cookies=f['cookies'], allow_redirects=False)
        try:
            n, t = int(u.headers.get('Content-Length') or 0), u.headers.get('Content-Type', '')
            if u.status_code != 200 or t.startswith('text/') or n > MAX: print('file', u.status_code, t, n, flush=True); return web.Response(status=502, text='Сайт не отдал файл')
            o = web.StreamResponse(headers={'Content-Type': 'video/mp4' if f['ext'] == 'mp4' else (t or 'image/jpeg'), 'Cache-Control': 'no-store', 'Content-Disposition': f"attachment; filename=\"Lovi.{f['ext']}\"; filename*=UTF-8''{quote('Лови')}.{f['ext']}"})
            if n: o.content_length = n
            await o.prepare(r); done = 0
            async for c in u.aiter_content():
                done += len(c)
                if done > MAX: break
                await o.write(c)
            await o.write_eof(); return o
        finally: await u.aclose()


@web.middleware
async def cors(r, handler):
    o = r.headers.get('Origin'); ok = o in ORIGINS
    if r.method == 'OPTIONS': a = web.Response(status=204)
    elif o and not ok: a = web.Response(status=403)
    else: a = await handler(r)
    if ok and not a.prepared: a.headers.update({'Access-Control-Allow-Origin': o, 'Access-Control-Allow-Headers': 'Content-Type', 'Access-Control-Expose-Headers': 'Content-Length', 'Access-Control-Max-Age': '86400', 'Vary': 'Origin'})
    return a
async def early(r, a):
    o = r.headers.get('Origin')
    if o in ORIGINS: a.headers['Access-Control-Allow-Origin'] = o; a.headers['Access-Control-Expose-Headers'] = 'Content-Length'


def app():
    a = web.Application(middlewares=[cors], client_max_size=16384); a.on_response_prepare.append(early)
    async def ping(r): return web.json_response(dict(ok=True))
    async def root(r): raise web.HTTPFound('https://lisan-arabic.github.io/lisan/lovi/')
    a.router.add_get('/', root); a.router.add_get('/ping', ping); a.router.add_post('/find', find); a.router.add_get('/file/{t}', file); a.router.add_route('OPTIONS', '/{x:.*}', ping); return a
if __name__ == '__main__': web.run_app(app(), port=int(os.environ.get('PORT', 8080)))
