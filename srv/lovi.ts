// Сервер «Лови» для iPhone: находит видео по ссылке и передаёт файл в браузер. Видео не хранит.
const ORIGINS = (Deno.env.get("LOVI_ORIGINS") ?? "https://lisan-arabic.github.io").split(",");
const BASE = Deno.env.get("SUPABASE_URL") ?? "", KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "local";
const CAP = 4e9, MAX = 200 * 1048576; // трафик в месяц, размер одного файла
const UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15";
const CDN = /(^|\.)(tiktok\.com|tiktokcdn\.com|tiktokcdn-us\.com|tiktokcdn-eu\.com|tiktokv\.com|tiktokv\.us|cdninstagram\.com|fbcdn\.net|ibytedtos\.com|byteoversea\.com)$/;
const LINK = /https?:\/\/(?:(?:[\w-]+\.)?instagram\.com\/(?:(?:[\w.]+\/)?(?:p|reel|reels|tv)\/[\w-]+|share\/[\w\/-]+)|(?:vm|vt)\.tiktok\.com\/[\w-]+|(?:[\w-]+\.)?tiktok\.com\/(?:@[^\/\s]*\/(?:video|photo)\/\d+|(?:v|embed|embed\/v2|share\/video)\/\d+|t\/[\w-]+))[^\s"'<>]*/i;
type J = any;
class Fail extends Error {}
const TT = "https://www.tiktok.com/", IG = "https://www.instagram.com/";
const page = (u: string) => fetch(u, { headers: { "User-Agent": UA, "Accept-Language": "en-US,en;q=0.9,ru;q=0.8", Accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Sec-Fetch-Mode": "navigate", "Sec-Fetch-Dest": "document", "Sec-Fetch-Site": "none" }, signal: AbortSignal.timeout(25000) });
const good = (u: string) => { try { const x = new URL(u); return x.protocol === "https:" && CDN.test(x.hostname.toLowerCase()); } catch { return false; } };
// Перенаправления проверяем сами: файл можно брать только с адресов TikTok и Instagram
async function grab(u: string, ref: string, ck: string, range?: string) {
  for (let n = 0; n < 5; n++) {
    if (!good(u)) throw new Fail("Не удалось найти файл");
    const h: Record<string, string> = { "User-Agent": UA, Referer: ref, Accept: "*/*" };
    if (ck && /(^|\.)tiktok\.com$/.test(new URL(u).hostname)) h.Cookie = ck;
    if (range) h.Range = range;
    const r = await fetch(u, { headers: h, redirect: "manual" });
    if (r.status < 300 || r.status > 399) return r;
    await r.body?.cancel(); u = new URL(r.headers.get("location") ?? "", u).href;
  }
  throw new Fail("Не удалось найти файл");
}
async function isVideo(u: string, ref: string, ck: string) {
  try { const r = await grab(u, ref, ck, "bytes=0-99"), d = r.body!.getReader(), { value: b } = await d.read(); await d.cancel(); return r.ok && !!b && b[0] === 0 && b[1] === 0 && b[2] === 0; } catch { return false; }
}
const enc = new TextEncoder(), b64 = (b: Uint8Array) => btoa(Array.from(b, (x) => String.fromCharCode(x)).join("")).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const un64 = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const hk = crypto.subtle.importKey("raw", enc.encode("lovi-file:" + KEY), { name: "HMAC", hash: "SHA-256" }, false, ["sign", "verify"]);
async function seal(o: J) { const p = b64(enc.encode(JSON.stringify({ ...o, t: Date.now() + 18e5 }))); return p + "." + b64(new Uint8Array(await crypto.subtle.sign("HMAC", await hk, enc.encode(p)))); }
async function open(s: string) { try { const [p, m] = s.split("."); if (!await crypto.subtle.verify("HMAC", await hk, un64(m), enc.encode(p))) return null; const o = JSON.parse(new TextDecoder().decode(un64(p))); return o.t > Date.now() ? o : null; } catch { return null; } }
async function item(kind: string, q: string, title: string, author: string, u: string, ref: string, ck = "", size = 0) { return { kind, q, title: title.split("\n")[0].trim().slice(0, 120), author, size, file: await seal({ u, r: ref, c: ck, k: kind }) }; }

async function tiktok(link: string) {
  let r = await page(link), t = await r.text(); const id = r.url.match(/\/(?:video|photo|v|embed)\/(?:v2\/)?(\d+)/)?.[1];
  if (!id) throw new Fail("TikTok не открыл ролик: он удалён или ссылка не работает. Скопируйте её заново");
  let it: J, code = 0, ck = "";
  for (let n = 0; n < 3; n++) {
    if (n || r.url.includes("/photo/")) { r = await page(TT + "@/video/" + id); t = await r.text(); }
    const m = t.match(/__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)<\/script>/);
    if (m) { const s = JSON.parse(m[1]).__DEFAULT_SCOPE__ ?? {}, d = s["webapp.video-detail"] ?? s["webapp.reflow.video.detail"] ?? {}; it = d.itemInfo?.itemStruct; code = d.statusCode ?? 0; ck = r.headers.getSetCookie().map((c) => c.split(";")[0]).join("; "); if (it || code) break; }
    await new Promise((f) => setTimeout(f, 800));
  }
  if (!it) throw new Fail(code ? "Ролик удалён, закрыт или недоступен" : "TikTok не отдал страницу. Попробуйте ещё раз через минуту");
  const title = it.desc ?? "", who = it.author?.uniqueId ?? "", v = it.video ?? {};
  const pics = (it.imagePost?.images ?? []).map((x: J) => x.imageURL?.urlList?.[0]).filter(Boolean);
  if (pics.length) return Promise.all(pics.map((u: string) => item("photo", "Фото", title, who, u, TT, ck)));
  const all = (v.bitrateInfo ?? []).map((b: J) => { const p = b.PlayAddr ?? {}, c = (String(b.CodecType ?? "") + (p.UrlKey ?? "")).toLowerCase(); return { bad: /bytevc2|h266|vvc/.test(c), avc: c.includes("h264"), q: Math.min(+p.Width || 0, +p.Height || 0), rate: +b.Bitrate || 0, us: p.UrlList ?? [], size: +p.DataSize || 0 }; }).filter((x: J) => !x.bad && x.us.length).sort((a: J, b: J) => b.q - a.q || +b.avc - +a.avc || b.rate - a.rate);
  if (v.playAddr) all.push({ q: Math.min(v.width ?? 0, v.height ?? 0), us: [v.playAddr], size: 0 });
  for (const x of all.slice(0, 2).concat(all.slice(2).slice(-1))) for (const u of x.us) if (await isVideo(u, TT, ck)) return [await item("video", x.q ? x.q + "p" : "Видео", title, who, u, TT, ck, x.size)];
  throw new Fail(all.length ? "TikTok не отдал файл. Попробуйте ещё раз" : "По этой ссылке нет видео");
}
function walk(o: J, hit: (o: J) => boolean, d = 0): J { if (!o || typeof o !== "object" || d > 40) return null; if (!Array.isArray(o) && hit(o)) return o; for (const v of Object.values(o)) { const r = walk(v, hit, d + 1); if (r) return r; } return null; }
async function insta(link: string) {
  const r = await page(link); let t = await r.text(); const re = /\/(?:p|reel|reels|tv)\/([\w-]+)/, code = r.url.match(re)?.[1] ?? link.match(re)?.[1];
  if (!code) throw new Fail("Instagram не открыл эту ссылку");
  const hit = (o: J) => (o.code === code || o.shortcode === code) && ["video_versions", "carousel_media", "video_url", "edge_sidecar_to_children", "image_versions2", "display_url"].some((k) => o[k]);
  let m: J = null;
  for (const kind of ["", "reel", "p"]) {
    if (kind) t = await (await page(`${IG}${kind}/${code}/`)).text();
    for (const [, x] of t.matchAll(/<script type="application\/json"[^>]*>([\s\S]*?)<\/script>/g)) if (x.includes(code) && /video_versions|carousel_media|video_url|image_versions2|display_url/.test(x)) { try { m = walk(JSON.parse(x), hit); } catch { /* другой блок */ } if (m) break; }
    if (m) break;
  }
  if (!m) throw new Fail("Instagram просит войти, чтобы показать этот пост");
  const kids: J[] = m.carousel_media ?? m.edge_sidecar_to_children?.edges?.map((e: J) => e.node) ?? [m], title = m.caption?.text ?? "", who = (m.user ?? m.owner)?.username ?? "", out = [], area = (x: J) => (x.width ?? 0) * (x.height ?? 0), top = (a: J[]) => a.reduce((x, y) => area(y) > area(x) ? y : x);
  for (const k of kids.slice(0, 20)) {
    const vs = (k.video_versions ?? []).filter((x: J) => x.url), ps = k.image_versions2?.candidates ?? [];
    if (vs.length || k.video_url) { const b = vs.length ? top(vs) : { url: k.video_url, ...k.dimensions }, q = Math.min(b.width ?? 0, b.height ?? 0); out.push(await item("video", q ? q + "p" : "Видео", title, who, b.url, IG)); }
    else { const u = ps.length ? top(ps).url : k.display_url; if (u) out.push(await item("photo", "Фото", title, who, u, IG)); }
  }
  if (!out.length) throw new Fail("По этой ссылке нет видео или фото");
  return out;
}
// Считаем переданные байты, чтобы бесплатного трафика хватило и счётчику «Лови»
async function traffic(n: number) { if (!BASE) return 0; try { const r = await fetch(BASE + "/rest/v1/rpc/lovi_traffic", { method: "POST", headers: { apikey: KEY, ...(KEY.startsWith("ey") ? { Authorization: "Bearer " + KEY } : {}), "Content-Type": "application/json" }, body: JSON.stringify({ p_add: Math.round(n) }) }); return r.ok ? Number(await r.json()) : Infinity; } catch { return Infinity; } }
const hits = new Map<string, number[]>();
function often(ip: string) { const n = Date.now(), a = (hits.get(ip) ?? []).filter((x) => x > n - 6e5); a.push(n); if (hits.size > 3000) hits.clear(); hits.set(ip, a); return a.length > 30; }

Deno.serve(async (q) => {
  const o = q.headers.get("origin") ?? "", ok = ORIGINS.includes(o), H: Record<string, string> = ok ? { "Access-Control-Allow-Origin": o, "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Expose-Headers": "Content-Length", "Access-Control-Max-Age": "86400", Vary: "Origin" } : {};
  const say = (b: J, s = 200) => Response.json(b, { status: s, headers: { ...H, "Cache-Control": "no-store" } }), url = new URL(q.url);
  if (q.method === "OPTIONS") return new Response(null, { status: 204, headers: H });
  if (url.pathname.endsWith("/ping")) return say({ ok: true });
  if (!ok) return say({ ok: false }, 403);
  try {
    if (url.pathname.endsWith("/find") && q.method === "POST") {
      if (often((q.headers.get("x-forwarded-for") ?? "").split(",")[0])) return say({ ok: false, error: "Слишком много ссылок подряд. Подождите несколько минут" }, 429);
      const raw = String((JSON.parse((await q.text()).slice(0, 8000)))?.url ?? ""), m = raw.match(LINK);
      if (!m) return say({ ok: false, error: /youtu/i.test(raw) ? "С YouTube на iPhone пока не скачивается. На Android «Лови» умеет" : "Это не ссылка на видео из TikTok или Instagram" }, 400);
      if (await traffic(0) > CAP) return say({ ok: false, error: "Бесплатный трафик на этот месяц закончился. Первого числа всё снова заработает" });
      const u = m[0].replace(/^http:/i, "https:").replace(/[)\].,;!]+$/, "");
      return say({ ok: true, items: await (/tiktok\.com/i.test(new URL(u).hostname) ? tiktok(u) : insta(u)) });
    }
    if (url.pathname.endsWith("/file")) {
      const f = await open(url.searchParams.get("t") ?? ""); if (!f) return say({ ok: false }, 410);
      const r = await grab(f.u, f.r, f.c), n = Number(r.headers.get("content-length") ?? 0), type = r.headers.get("content-type") ?? "";
      if (!r.ok || /^text\//.test(type) || n > MAX) { await r.body?.cancel(); console.log("file", r.status, type, n); return say({ ok: false }, 502); }
      if (await traffic(n || 2e7) > CAP) { await r.body?.cancel(); return say({ ok: false }, 503); }
      return new Response(r.body, { headers: { ...H, "Content-Type": f.k === "video" ? "video/mp4" : type || "image/jpeg", "Cache-Control": "no-store", ...(n ? { "Content-Length": String(n) } : {}) } });
    }
  } catch (e) { if (e instanceof Fail) return say({ ok: false, error: e.message }); console.log("err", String(e)); return say({ ok: false, error: "Сайт не ответил. Попробуйте ещё раз" }); }
  return say({ ok: false }, 404);
});
