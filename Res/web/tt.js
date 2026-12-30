// Работает на открытой странице TikTok: берёт адреса видео из данных самой страницы.
(async function () {
  const MODE = '__MODE__', AUDIO = __AUDIO__, GRAB = '__GRAB__';
  if (window.__vdBusy) return; window.__vdBusy = true;
  const done = (o) => Vd.igResult(JSON.stringify(o));
  const sleep = (t) => new Promise((r) => setTimeout(r, t));
  const id = () => (location.pathname.match(/\/(?:video|photo|v|embed|embed\/v2)\/(\d+)/) || [])[1] || '';
  function detail() {
    const e = document.getElementById('__UNIVERSAL_DATA_FOR_REHYDRATION__'); return e ? parse(e.textContent) : null;
  }
  function parse(text) {
    try { const s = (JSON.parse(text) || {}).__DEFAULT_SCOPE__ || {}; return s['webapp.video-detail'] || s['webapp.reflow.video.detail'] || null; } catch (x) { return null; }
  }
  // На странице фото данных нет, но по адресу /video/ с тем же номером они есть
  async function other() {
    const n = id(); if (!n) return null;
    try {
      const r = await fetch('/' + (location.pathname.split('/')[1] || '@') + '/video/' + n, { credentials: 'include' }), m = (await r.text()).match(/__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)<\/script>/);
      return m ? parse(m[1]) : null;
    } catch (e) { return null; }
  }
  const https = (u) => (u || '').replace(/^\/\//, 'https://');
  // www.tiktok.com/aweme/... отдаёт битые файлы
  const good = (u) => { try { const x = new URL(https(u)); return x.protocol === 'https:' && x.hostname !== 'www.tiktok.com'; } catch (e) { return false; } };
  const media = (url, key, size) => ({ url: https(url), key: key || '', hls: false, headers: { 'User-Agent': navigator.userAgent, 'Referer': 'https://www.tiktok.com/' }, size: +size || 0 });
  function files(v) {
    const out = [];
    for (const b of v.bitrateInfo || []) {
      const p = b.PlayAddr || {}, k = p.UrlKey || '', c = (b.CodecType || k).toLowerCase();
      if (/bytevc2|h266|vvc/.test(c + k)) continue; // телефон это не проигрывает
      const hevc = /h265|hvc|hev|bytevc1/.test(c + k), res = +((k.match(/_(\d+)p_/) || [])[1] || 0); let w = +p.Width || 0, h = +p.Height || 0;
      let q = Math.min(w, h) || (res === 540 ? 576 : res);
      if (!w && q) { const r = (v.width || 9) / (v.height || 16); w = r < 1 ? q : Math.round(q * r); h = r < 1 ? Math.round(q / r) : q; }
      (p.UrlList || []).filter(good).forEach((u, i) => { if (/\/media-video-hvc1\//.test(u)) return; out.push({ kind: 'direct', video: media(u, k, p.DataSize), audio: null, silent: false, ext: 'mp4', w, h, q, fps: 0, codec: hevc ? 'hevc' : 'avc', br: +b.Bitrate || 0, cdn: i }); });
    }
    const pa = typeof v.playAddr === 'string' ? [v.playAddr] : (v.playAddr || []).map((x) => x.src || x);
    const w = +v.width || 0, h = +v.height || 0;
    pa.filter(good).forEach((u) => { if (!out.some((o) => o.video.url === https(u))) out.push({ kind: 'direct', video: media(u, 'play', 0), audio: null, silent: false, ext: 'mp4', w, h, q: Math.min(w, h), fps: 0, codec: /265|hvc/.test(v.codecType || '') ? 'hevc' : 'avc', br: 0, cdn: 0 }); });
    return out;
  }
  function candidates(v) {
    const out = files(v);
    if (AUDIO) return out.sort((a, b) => (a.video.size || 1e12) - (b.video.size || 1e12) || a.cdn - b.cdn).slice(0, 4).map((c) => ({ kind: 'audio', video: c.video, audio: null, silent: false, ext: 'm4a', w: 0, h: 0, q: 0, fps: 0, codec: 'aac', br: 0 }));
    // H.264 открывается везде, но если в нём только маленькая копия, берём оригинал
    const top = Math.max(0, ...out.map((c) => c.q)), h264 = Math.max(0, ...out.filter((c) => c.codec === 'avc').map((c) => c.q)), safe = MODE === 'compat' && h264 >= top * 0.6;
    const key = (c) => [safe ? (c.codec === 'avc' ? 1 : 0) : 0, c.q, c.codec === 'avc' ? 1 : 0, c.br, -c.cdn];
    return out.sort((a, b) => { const x = key(a), y = key(b); for (let i = 0; i < x.length; i++) if (x[i] !== y[i]) return y[i] - x[i]; return 0; }).slice(0, 8);
  }
  // Запасной путь: файл качает сама страница и по кускам отдаёт приложению
  async function grab(v) {
    const all = files(v), same = all.filter((c) => c.video.key === GRAB), list = (same.length ? same : all.filter((c) => c.codec === 'avc')); let err = 'нет адреса';
    for (const c of list) {
      try {
        const r = await fetch(c.video.url, { credentials: 'include' }); if (!r.ok || !/video|octet/.test(r.headers.get('content-type') || 'video')) { err = 'HTTP ' + r.status; continue; }
        const total = +r.headers.get('content-length') || c.video.size || 0, rd = r.body.getReader(); Vd.begin(total);
        for (;;) { const x = await rd.read(); if (x.done) break; for (let i = 0; i < x.value.length; i += 98304) { let s = ''; const p = x.value.subarray(i, i + 98304); for (let j = 0; j < p.length; j += 8192) s += String.fromCharCode.apply(null, p.subarray(j, j + 8192)); if (!Vd.chunk(btoa(s))) return done({ ok: false, error: 'STOP' }); } }
        return done({ ok: true });
      } catch (e) { err = String(e && e.message || e); }
    }
    done({ ok: false, error: err });
  }
  try {
    if (/^\/login/.test(location.pathname)) return done({ ok: false, error: 'TT_LOGIN' });
    let d = null;
    for (let i = 0; i < 24; i++) { d = detail(); if (!d && (i === 3 || i === 12) && id()) d = await other(); if (d && (d.itemInfo || d.statusCode)) break;
      if (i > 5 && !id() && /^\/(?:|explore\/?|foryou\/?|[a-z]{2}(?:-[A-Z]{2})?\/?)$/.test(location.pathname)) return done({ ok: false, error: 'TT_HOME' }); await sleep(500); }
    if (/^\/login/.test(location.pathname)) return done({ ok: false, error: 'TT_LOGIN' });
    if (!d) return done({ ok: false, error: id() ? 'TT_EMPTY' : 'BAD_LINK' });
    const m = (d.itemInfo || {}).itemStruct;
    if (!m || (!m.video && !m.imagePost)) {
      if (m && m.isContentClassified) return done({ ok: false, error: 'TT_LOGIN' });
      const s = +d.statusCode || 0; return done({ ok: false, error: s === 10216 || s === 10222 ? 'private video' : s ? 'video unavailable (TikTok ' + s + ')' : 'NO_VIDEO' });
    }
    if (GRAB) return await grab(m.video || {});
    const user = (m.author || {}).uniqueId || (typeof m.author === 'string' ? m.author : ''), title = ((m.desc || '').split('\n')[0].trim() || (user ? 'TikTok ' + user : 'Видео TikTok')).slice(0, 120), vid = String(m.id || id());
    const ph = ((m.imagePost || {}).images || []).map((x) => x.imageURL || {}).filter((x) => (x.urlList || []).length);
    if (ph.length && !AUDIO) return done({ ok: true, items: ph.map((x, i) => ({ id: vid + '_' + (i + 1), title, author: user, duration: 0, thumb: '', candidates: x.urlList.map((u) => ({ kind: 'photo', video: media(u, '', 0), audio: null, silent: false, ext: 'jpg', w: 0, h: 0, q: 0, fps: 0, codec: '', br: 0 })) })) });
    let c = candidates(m.video || {});
    if (!c.length && AUDIO && good((m.music || {}).playUrl)) c = [{ kind: 'audio', video: media(m.music.playUrl, '', 0), audio: null, silent: false, ext: 'm4a', w: 0, h: 0, q: 0, fps: 0, codec: 'aac', br: 0 }];
    if (!c.length) return done({ ok: false, error: 'NO_VIDEO' });
    done({ ok: true, items: [{ id: vid, title, author: user, duration: +(m.video || {}).duration || 0, thumb: '', candidates: c }] });
  } catch (e) { done({ ok: false, error: String(e && e.message || e) }); }
})();
