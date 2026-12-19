/* «Мои долги» — сервис-воркер версии 2 */
const CACHE = 'moi-dolgi-v3-1';
const ASSETS = ['./', './index.html', './manifest.json', './icon-192.png', './icon-512.png', './icon-maskable-512.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(ASSETS)));
  // новая версия ждёт, пока пользователь нажмёт «Обновить» (или все вкладки закроются)
});
self.addEventListener('message', e => { if (e.data && e.data.type === 'SKIP_WAITING') self.skipWaiting(); });
self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== location.origin) return;
  if (req.mode === 'navigate') {
    e.respondWith(
      fetch(req).then(res => {
        if (res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put('./index.html', copy)); }
        return res;
      }).catch(() => caches.match('./index.html'))
    );
    return;
  }
  e.respondWith(
    caches.match(req).then(hit => hit || fetch(req).then(res => {
      if (res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put(req, copy)); }
      return res;
    }))
  );
});

/* Нажатие на уведомление открывает приложение */
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({type: 'window', includeUncontrolled: true}).then(list => {
    for (const c of list) { if ('focus' in c) return c.focus(); }
    return self.clients.openWindow('./index.html');
  }));
});

/* Фоновая проверка сроков (Chrome, только для установленного приложения; как часто — решает телефон) */
function idbGet(key) {
  return new Promise(resolve => {
    try {
      const req = indexedDB.open('moi-dolgi', 1);
      req.onupgradeneeded = () => req.result.createObjectStore('kv');
      req.onsuccess = () => {
        const db = req.result;
        try {
          const g = db.transaction('kv').objectStore('kv').get(key);
          g.onsuccess = () => { resolve(g.result); db.close(); };
          g.onerror = () => { resolve(null); db.close(); };
        } catch (err) { resolve(null); db.close(); }
      };
      req.onerror = () => resolve(null);
    } catch (err) { resolve(null); }
  });
}
function idbPut(key, val) {
  return new Promise(resolve => {
    try {
      const req = indexedDB.open('moi-dolgi', 1);
      req.onupgradeneeded = () => req.result.createObjectStore('kv');
      req.onsuccess = () => {
        const db = req.result;
        try { const tx = db.transaction('kv', 'readwrite'); tx.objectStore('kv').put(val, key); tx.oncomplete = () => { db.close(); resolve(); }; }
        catch (err) { db.close(); resolve(); }
      };
      req.onerror = () => resolve();
    } catch (err) { resolve(); }
  });
}
function ymd(d) { return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); }
async function checkDue() {
  const snap = await idbGet('snapshot');
  if (!snap || !snap.notify || !Array.isArray(snap.debts)) return;
  const today = new Date(); today.setHours(0, 0, 0, 0);
  const todayStr = ymd(today);
  const sent = (await idbGet('swNotified')) || {};
  const cur = snap.currency || '₽';
  const fmt = n => { const s = new Intl.NumberFormat('ru-RU', {maximumFractionDigits: 2}).format(n); return (cur === '$' || cur === '€' || cur === '£') ? cur + s : s + ' ' + cur; };
  for (const d of snap.debts) {
    const [y, m, dd] = d.dueDate.split('-').map(Number);
    const days = Math.round((new Date(y, m - 1, dd) - today) / 86400000);
    if (days > 1 || sent[d.id] === todayStr) continue;
    const title = days < 0 ? 'Просрочен долг' : days === 0 ? 'Срок возврата сегодня' : 'Срок возврата завтра';
    const body = d.direction === 'owed' ? `${d.name} должен тебе ${fmt(d.rem)}` : `Ты должен ${d.name} ${fmt(d.rem)}`;
    await self.registration.showNotification(title, {body, tag: 'due-' + d.id, icon: 'icon-192.png', badge: 'icon-192.png'});
    sent[d.id] = todayStr;
  }
  await idbPut('swNotified', sent);
}
self.addEventListener('periodicsync', e => { if (e.tag === 'due-check') e.waitUntil(checkDue()); });
