// PC방 게임 점검 — 오프라인용 서비스 워커. 파일을 바꾸면 VERSION을 올리세요.
const VERSION = 'pcbang-v14';
const FILES = ['./', './index.html', './app.js', './data.js', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png', './pc-check.ps1', './pc-check.bat', './game-test.ps1', './game-test.bat'];
self.addEventListener('install', e => {
  // 브라우저 HTTP 캐시를 거치지 않고 서버에서 새로 받아 저장(옛 app.js 가 새 VERSION 캐시에 들어가지 않게)
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(FILES.map(u => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== VERSION && k !== 'pcbang-fonts').map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET') return;
  // 글꼴: 캐시 먼저, 없으면 네트워크 후 저장
  if (url.hostname === 'fonts.googleapis.com' || url.hostname === 'fonts.gstatic.com' || (url.hostname === 'cdn.jsdelivr.net' && url.pathname.startsWith('/gh/orioncactus/pretendard'))) {
    e.respondWith(caches.open('pcbang-fonts').then(async c => { const hit = await c.match(e.request); if (hit) return hit; try { const res = await fetch(e.request); if (res.ok) c.put(e.request, res.clone()); return res; } catch (err) { return hit || Response.error(); } }));
    return;
  }
  if (url.origin !== location.origin) return;
  // 앱 파일: 캐시 먼저, 없으면 네트워크
  e.respondWith(caches.match(e.request, { ignoreSearch: true }).then(hit => hit || fetch(e.request).then(res => { if (res.ok) caches.open(VERSION).then(c => c.put(e.request, res.clone())); return res; }).catch(() => caches.match('./index.html'))));
});
