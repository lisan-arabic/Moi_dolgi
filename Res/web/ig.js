// Работает на открытой странице Instagram: находит оригинал видео в данных самой страницы.
(async function () {
  const LOGGED = __LOGGED__, MODE = '__MODE__', AUDIO = __AUDIO__, APP = '936619743392459';
  if (window.__vdBusy) return; window.__vdBusy = true;
  const done = (o) => Vd.igResult(JSON.stringify(o));
  const sleep = (t) => new Promise((r) => setTimeout(r, t));
  const AB = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  const path = location.pathname;
  const code = (path.match(/\/(?:p|reel|reels|tv)\/([\w-]+)/) || [])[1] || '';
  let story = (path.match(/\/stories\/[^/]+\/(\d+)/) || [])[1] || '';
  const highlight = /\/stories\/highlights\//.test(path) ? story : '';
  let pk = highlight ? '' : story;
  if (code) { let n = 0n; for (const c of (code.length > 28 ? code.slice(0, -28) : code)) n = n * 64n + BigInt(AB.indexOf(c)); pk = n.toString(); }

  function walk(o, hit, depth) {
    if (!o || typeof o !== 'object' || depth > 40) return null;
    if (hit(o)) return o;
    for (const k in o) { const r = walk(o[k], hit, depth + 1); if (r) return r; }
    return null;
  }
  const isMedia = (o) => (o.video_versions || o.carousel_media || o.video_url || o.edge_sidecar_to_children) &&
    ((code && (o.code === code || o.shortcode === code)) || (pk && String(o.pk || o.id || '').split('_')[0] === pk));
  // Публикация с фото: берём, только если точно не видео
  const isPhoto = (o) => ((code && (o.code === code || o.shortcode === code)) || (pk && String(o.pk || o.id || '').split('_')[0] === pk)) &&
    ((o.image_versions2 && o.media_type === 1) || (o.display_url && o.is_video === false));
  function photo(m) {
    let best = null;
    for (const c of ((m.image_versions2 || {}).candidates || [])) if (c.url && (!best || (c.width || 0) * (c.height || 0) > (best.width || 0) * (best.height || 0))) best = c;
    if (!best && m.display_url) best = { url: m.display_url };
    return best ? [{ kind: 'photo', video: media(best.url), audio: null, silent: false, ext: 'jpg', w: best.width || 0, h: best.height || 0, q: 0, fps: 0, codec: '', br: 0 }] : [];
  }
  function scan() {
    for (const s of document.querySelectorAll('script[type="application/json"]')) {
      const t = s.textContent;
      if (!/video_versions|carousel_media|video_url|edge_sidecar|image_versions2|display_url/.test(t)) continue;
      try { const j = JSON.parse(t), m = walk(j, isMedia, 0) || walk(j, isPhoto, 0); if (m) return m; } catch (e) {}
    }
    return null;
  }
  async function api(u) {
    const r = await fetch(u, { headers: { 'X-IG-App-ID': APP, 'X-ASBD-ID': '359341', 'X-Requested-With': 'XMLHttpRequest' }, credentials: 'include' });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return r.json();
  }
  const codec = (c) => { c = (c || '').toLowerCase(); return c.startsWith('avc') ? 'avc' : /^(hev|hvc)/.test(c) ? 'hevc' : /^vp0?9/.test(c) ? 'vp9' : c.startsWith('av01') ? 'av1' : c; };
  const media = (url) => ({ url, hls: false, headers: { 'User-Agent': navigator.userAgent, 'Referer': 'https://www.instagram.com/' }, size: 0 });
  function candidates(m) {
    const out = [], P = { avc: 3, vp9: 2, hevc: 1, av1: 0 };
    const add = (kind, v, a, w, h, c, br) => out.push({ kind, video: media(v), audio: a ? media(a) : null, silent: false, ext: 'mp4', w, h, q: Math.min(w, h) || 0, fps: 0, codec: c, br });
    for (const v of m.video_versions || []) if (v.url) {
      // Instagram часто не пишет размер прямых ссылок; на деле это 480p, поэтому поток с полным размером важнее
      const ow = m.original_width || 9, oh = m.original_height || 16, k = 480 / Math.min(ow, oh);
      add('direct', v.url, null, v.width || Math.round(ow * k), v.height || Math.round(oh * k), 'avc', 0);
    }
    if (m.video_url) add('direct', m.video_url, null, (m.dimensions || {}).width || 0, (m.dimensions || {}).height || 0, 'avc', 0);
    const mpd = m.video_dash_manifest || (m.dash_info || {}).video_dash_manifest;
    if (mpd) try {
      const x = new DOMParser().parseFromString(mpd, 'text/xml'); let au = null; const vs = [];
      for (const r of x.querySelectorAll('Representation')) {
        const s = r.closest('AdaptationSet'), g = (k) => r.getAttribute(k) || (s && s.getAttribute(k)) || '';
        const b = r.querySelector('BaseURL'); if (!b) continue;
        const url = b.textContent.trim(), br = +g('bandwidth') || 0, audio = /audio/.test(g('mimeType') + g('contentType'));
        if (audio) { if (!au || br > au.br) au = { url, br }; } else vs.push({ url, br, w: +g('width'), h: +g('height'), c: codec(g('codecs')) });
      }
      const silent = m.has_audio === false;
      if (au || silent) for (const v of vs) { add('mp4', v.url, au && au.url, v.w, v.h, v.c, v.br); out[out.length - 1].silent = !au; }
    } catch (e) {}
    if (AUDIO) {
      const tr = out.filter((c) => c.audio).map((c) => c.audio), dr = out.filter((c) => c.kind === 'direct').map((c) => c.video);
      return tr.slice(0, 1).concat(dr.slice(-1)).map((v) => ({ kind: 'audio', video: v, audio: null, silent: false, ext: 'm4a', w: 0, h: 0, q: 0, fps: 0, codec: 'aac', br: 0 }));
    }
    const key = (c) => [MODE === 'compat' ? (c.codec === 'avc' ? 1 : 0) : 0, c.q, P[c.codec] || 0, c.kind === 'direct' ? 0 : 1, c.br];
    out.sort((a, b) => { const x = key(a), y = key(b); for (let i = 0; i < x.length; i++) if (x[i] !== y[i]) return y[i] - x[i]; return 0; });
    const seen = {};
    return out.filter((c) => { const k = c.kind + c.q + c.codec; return seen[k] ? false : (seen[k] = true); }).slice(0, 8);
  }
  function items(m) {
    const kids = m.carousel_media || ((m.edge_sidecar_to_children || {}).edges || []).map((e) => e.node);
    const list = kids.length ? kids : [m];
    const cap = ((m.caption || {}).text || '').split('\n')[0].trim(), user = ((m.user || m.owner || {}).username) || '';
    const r = [];
    list.forEach((k, i) => {
      let c = candidates(k); if (!c.length && !AUDIO && !k.video_versions && !k.video_url && !k.video_dash_manifest) c = photo(k); if (!c.length) return;
      r.push({ id: (code || pk) + (kids.length ? '_' + (i + 1) : ''), title: (cap || (user ? 'Instagram ' + user : 'Видео Instagram')).slice(0, 120), author: user,
        duration: k.video_duration || 0, thumb: '', candidates: c });
    });
    return r;
  }
  try {
    if (/^\/accounts\/login|^\/challenge/.test(path)) return done({ ok: false, error: 'LOGIN' });
    if (highlight || (/^\/stories\//.test(path) && !story)) {
      if (!LOGGED) return done({ ok: false, error: 'LOGIN' });
      let id = 'highlight:' + highlight;
      if (!highlight) { const u = await api('/api/v1/users/web_profile_info/?username=' + encodeURIComponent(path.split('/')[2])); id = u.data.user.id; }
      const d = await api('/api/v1/feed/reels_media/?reel_ids=' + encodeURIComponent(id));
      const reel = (d.reels || {})[id] || (d.reels_media || [])[0] || {}; let all = [];
      for (const m of reel.items || []) all = all.concat(items(Object.assign({ user: reel.user }, m)).map((x) => Object.assign(x, { id: String(m.pk) })));
      return done(all.length ? { ok: true, items: all.slice(0, 40) } : { ok: false, error: 'NO_VIDEO' });
    }
    if (!pk) return done({ ok: false, error: 'BAD_LINK' });
    let m = null, apiErr = '';
    if (LOGGED || story) try { m = ((await api('/api/v1/media/' + pk + '/info/')).items || [])[0]; } catch (e) { apiErr = String(e.message || e); }
    for (let i = 0; !m && i < 14; i++) { m = scan(); if (!m) await sleep(700); }
    if (m) { const it = items(m); return done(it.length ? { ok: true, items: it } : { ok: false, error: 'NO_VIDEO' }); }
    const og = document.querySelector('meta[property="og:video:secure_url"],meta[property="og:video"]');
    const v = [...document.querySelectorAll('video')].map((x) => x.currentSrc || x.src).find((s) => /^https/.test(s)) || (og && og.content);
    if (v) return done({ ok: true, items: items({ video_url: v }) });
    done({ ok: false, error: LOGGED ? 'NOT_FOUND ' + apiErr : 'LOGIN' });
  } catch (e) { done({ ok: false, error: String(e && e.message || e) }); }
})();
