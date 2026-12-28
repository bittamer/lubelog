// Caches the whole application shell. tool/build.sh replaces both placeholders.
const CACHE = 'shell-__VERSION__';
const ASSETS = __ASSETS__;

self.addEventListener('install', (event) => {
  // addAll is all-or-nothing, so an interrupted download never activates.
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(ASSETS)));
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith('shell-') && key !== CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== location.origin || url.pathname.startsWith('/api/')) return;
  // Cached responses keep their COOP and COEP headers, so OPFS stays available offline.
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    const target = event.request.mode === 'navigate' ? './' : event.request;
    return (await cache.match(target, { ignoreSearch: true })) ?? fetch(event.request);
  })());
});
