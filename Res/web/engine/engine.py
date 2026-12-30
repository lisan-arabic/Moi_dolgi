# Мост между yt-dlp и телефоном: сеть идёт через Java, JS-задачи YouTube решает WebView.
import base64, io, json, sys, types, urllib.parse, urllib.request
from email.message import Message

import js

from yt_dlp import YoutubeDL
from yt_dlp.cookies import LenientSimpleCookie
from yt_dlp.globals import supported_js_runtimes
from yt_dlp.networking.common import Features, RequestHandler, Response, register_rh, _REQUEST_HANDLERS
from yt_dlp.networking.exceptions import HTTPError, TransportError
from yt_dlp.utils import ExtractorError, DownloadError
from yt_dlp.utils._jsruntime import JsRuntime, JsRuntimeInfo
from yt_dlp.extractor.youtube.jsc._builtin import quickjs as _qjs
from yt_dlp.version import __version__ as VERSION


class _Runtime(JsRuntime):
    def _info(self):
        return JsRuntimeInfo(name='quickjs', path='webview', version='2099.1.1', version_tuple=(2099, 1, 1))


supported_js_runtimes.value['quickjs'] = _Runtime
_qjs.QuickJSJCP._run_js_runtime = lambda self, stdin: js.runSolver(stdin)


class _Hdr:
    def __init__(self, pairs):
        self._m = Message()
        for k, v in pairs:
            self._m[k] = v

    def info(self):
        return self._m


class AndroidRH(RequestHandler):
    _SUPPORTED_URL_SCHEMES = ('http', 'https')
    _SUPPORTED_PROXY_SCHEMES = None
    _SUPPORTED_FEATURES = (Features.NO_PROXY, Features.ALL_PROXY)

    def _check_extensions(self, extensions):
        super()._check_extensions(extensions)
        for k in ('cookiejar', 'timeout', 'legacy_ssl', 'keep_header_casing'):
            extensions.pop(k, None)

    def _send(self, request):
        jar = self._get_cookiejar(request)
        url, method, data = request.url, request.method, request.data
        if data is not None and not isinstance(data, bytes):
            data = data.read() if hasattr(data, 'read') else b''.join(data)
        headers = {k: v for k, v in self._get_headers(request).items() if k.lower() != 'accept-encoding'}
        own_cookie = any(k.lower() == 'cookie' for k in headers)
        for _ in range(12):
            h = dict(headers)
            if not own_cookie and (c := jar.get_cookie_header(url)):
                h['Cookie'] = c
            r = json.loads(js.Native.http(json.dumps({
                'url': url, 'method': method, 'headers': h,
                'timeout': int(self._calculate_timeout(request) * 1000),
                'body': base64.b64encode(data).decode() if data is not None else None})))
            if r.get('error'):
                raise TransportError(r['error'])
            pairs = r['headers']
            jar.extract_cookies(_Hdr(pairs), urllib.request.Request(url))
            loc = next((v for k, v in pairs if k.lower() == 'location'), None)
            if r['status'] in (301, 302, 303, 307, 308) and loc:
                url = urllib.parse.urljoin(url, loc)
                if r['status'] == 303 or (r['status'] in (301, 302) and method == 'POST'):
                    method, data = 'GET', None
                    headers = {k: v for k, v in headers.items() if k.lower() not in ('content-type', 'content-length')}
                continue
            res = Response(io.BytesIO(base64.b64decode(r['body'] or '')), url=url, headers={}, status=r['status'])
            for k, v in pairs:
                if k.lower() not in ('content-encoding', 'content-length', 'transfer-encoding'):
                    res.headers.add_header(k, v)
            if not 200 <= r['status'] < 300:
                raise HTTPError(res)
            return res
        raise TransportError("too many redirects")


_REQUEST_HANDLERS.clear()
register_rh(AndroidRH)


class _Log:
    def __init__(self):
        self.warnings = []

    def debug(self, m):
        js.Native.log(str(m)[:300])

    info = debug

    def warning(self, m):
        self.warnings.append(str(m)[:300])
        js.Native.log('W ' + str(m)[:300])

    def error(self, m):
        js.Native.log('E ' + str(m)[:300])


def _codec(c):
    c = (c or '').lower()
    for k, v in (('avc', 'avc'), ('h264', 'avc'), ('hev', 'hevc'), ('hvc', 'hevc'), ('h265', 'hevc'), ('vp09', 'vp9'),
                 ('vp9', 'vp9'), ('vp8', 'vp8'), ('av01', 'av1'), ('mp4a', 'aac'), ('aac', 'aac'), ('opus', 'opus'),
                 ('vorbis', 'vorbis')):
        if c.startswith(k):
            return v
    return c


def _media(f):
    headers = {k: v for k, v in (f.get('http_headers') or {}).items() if k.lower() not in ('accept-encoding', 'cookie')}
    if f.get('cookies'):  # TikTok отдаёт файл только вместе с cookies страницы
        c = LenientSimpleCookie(f['cookies'])
        headers['Cookie'] = '; '.join(f'{m.key}={m.coded_value}' for m in c.values())
    return {
        'url': f['url'], 'hls': 'm3u8' in (f.get('protocol') or ''),
        'headers': headers,
        'size': f.get('filesize') or f.get('filesize_approx') or 0}


def candidates(formats, mode='max', audio_only=False):
    """Упорядоченный список вариантов загрузки: от лучшего к запасным."""
    clean = [f for f in formats if 'watermark' not in (f.get('format_note') or '').lower()]
    formats = clean or formats
    vids, auds = [], []
    for f in formats:
        proto = f.get('protocol') or 'https'
        if proto not in ('http', 'https', 'm3u8', 'm3u8_native') or f.get('has_drm') or not f.get('url'):
            continue
        v, a = f.get('vcodec'), f.get('acodec')
        if v == 'none' and a != 'none':
            auds.append(f)
        elif v != 'none' and f.get('ext') in ('mp4', 'webm', 'mov', None):
            vids.append(f)

    def aud_key(f):
        return (f.get('language_preference') or -1, 'DRC' not in (f.get('format_note') or ''),
                'm3u8' not in (f.get('protocol') or ''), f.get('quality') or -1, f.get('abr') or f.get('tbr') or 0)

    def best_audio(codecs, hls):
        c = [f for f in auds if _codec(f.get('acodec')) in codecs or (hls and not f.get('acodec'))]
        c = [f for f in c if ('m3u8' in (f.get('protocol') or '')) == hls]
        return max(c, key=aud_key) if c else None

    if audio_only:
        # Готовая звуковая дорожка AAC, иначе вынимаем звук из самого маленького видео
        a = sorted((f for f in auds if _codec(f.get('acodec')) == 'aac' and 'm3u8' not in (f.get('protocol') or '')), key=aud_key, reverse=True)
        m = sorted((f for f in vids if f.get('acodec') != 'none' and f.get('ext') == 'mp4' and 'm3u8' not in (f.get('protocol') or '')), key=lambda f: f.get('height') or 0)
        return [{'kind': 'audio', 'video': _media(f), 'audio': None, 'silent': False, 'ext': 'm4a', 'w': 0, 'h': 0, 'q': 0, 'fps': 0, 'codec': 'aac'} for f in (a[:3] + m[:2])]

    out = []
    for f in vids:
        vc, hls = _codec(f.get('vcodec')), 'm3u8' in (f.get('protocol') or '')
        w, h = f.get('width') or 0, f.get('height') or 0
        side = min(w, h) if w and h else h
        # YouTube называет качество по меньшей стороне; широкие кадры чуть ниже 1080 остаются 1080
        q = max(side, round(max(w, h) * 9 / 16)) if w and h else side
        muxed = f.get('acodec') not in ('none',)
        if hls:
            kind = 'ts'
            audio = None if muxed else best_audio(('aac',), True)
        elif muxed:
            kind, audio = 'direct', None
        elif f.get('ext') == 'webm':
            kind, audio = 'webm', best_audio(('opus', 'vorbis'), False)
        else:
            kind, audio = 'mp4', best_audio(('aac',), False)
        silent = not muxed and not audio
        if silent and auds:
            continue
        sdr = (f.get('dynamic_range') or 'SDR') == 'SDR'
        pref = {'avc': 3, 'vp9': 2, 'hevc': 1, 'av1': 0}.get(vc, 0)
        key = (q if mode == 'max' else (vc == 'avc' or not vc, q), min(f.get('fps') or 0, 60) > 32, sdr, not hls,
               pref, f.get('source_preference') or 0, f.get('tbr') or 0)
        out.append((key, {
            'kind': kind, 'video': _media(f), 'audio': _media(audio) if audio else None, 'silent': silent,
            'ext': 'webm' if kind == 'webm' or (kind == 'direct' and f.get('ext') == 'webm') else 'mp4',
            'w': w, 'h': h, 'q': q, 'fps': round(f.get('fps') or 0), 'codec': vc}))
    out.sort(key=lambda t: t[0], reverse=True)
    res, seen = [], set()
    for _, c in out:
        k = (c['q'], c['fps'], c['codec'], c['kind'])
        if k not in seen:
            seen.add(k)
            res.append(c)
    return res[:8]


def _videos(info):
    if info.get('_type') in ('playlist', 'multi_video'):
        for e in info.get('entries') or []:
            if e:
                yield from _videos(e)
    elif info.get('formats') or info.get('url'):
        yield info


def extract(url, opts_json):
    opts = json.loads(opts_json)
    log = _Log()
    params = {
        'logger': log, 'quiet': True, 'noplaylist': True, 'playlistend': 20, 'cachedir': False,
        'js_runtimes': {'quickjs': {}}, 'socket_timeout': 25, 'extractor_retries': 2,
        'check_formats': None, 'ignore_no_formats_error': False, 'color': 'never', 'format': 'all',
        'allow_unplayable_formats': False, 'writesubtitles': False,
        'extractor_args': {'youtube': {'player_skip': ['initial_data']}},
    }
    if opts.get('clients'):
        params['extractor_args']['youtube']['player_client'] = opts['clients']
    jar = []
    try:
        with YoutubeDL(params) as ydl:
            for c in opts.get('cookies') or []:
                ydl.cookiejar.set_cookie(_cookie(*c))
            try:
                info = ydl.extract_info(url, download=False, process=True)
            finally:
                # гостевые cookies сохраняются между загрузками, как в обычном браузере
                jar = [[c.domain, c.name, c.value] for c in ydl.cookiejar if c.domain.endswith('youtube.com') and c.value][:20]
        items = []
        for v in _videos(info):
            if v.get('is_live'):
                raise ExtractorError('LIVE', expected=True)
            fmts = v.get('formats') or [v]
            for f in fmts:
                f.setdefault('http_headers', v.get('http_headers') or {})
            c = candidates(fmts, opts.get('mode', 'max'), bool(opts.get('audio')))
            if c:
                items.append({'id': str(v.get('id') or ''), 'title': (v.get('title') or 'video')[:150],
                              'author': v.get('uploader') or v.get('channel') or '',
                              'duration': v.get('duration') or 0, 'thumb': v.get('thumbnail') or '',
                              'candidates': c})
        if not items:
            raise ExtractorError('NO_VIDEO', expected=True)
        return json.dumps({'ok': True, 'items': items, 'engine': VERSION, 'cookies': jar})
    except (DownloadError, ExtractorError) as e:
        return json.dumps({'ok': False, 'error': str(e)[:600], 'warnings': log.warnings[-5:], 'engine': VERSION, 'cookies': jar})
    except Exception as e:
        import traceback
        js.Native.log(traceback.format_exc()[-1500:])
        return json.dumps({'ok': False, 'error': f'{type(e).__name__}: {e}'[:600], 'engine': VERSION})


def _cookie(domain, name, value):
    from http.cookiejar import Cookie
    return Cookie(0, name, value, None, False, domain, True, domain.startswith('.'), '/', True, True,
                  None, False, None, None, {})
