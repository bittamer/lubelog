// Offline shell for the prototype. tool/build.sh replaces BUILD_ID on each build.
const CACHE = 'dash-m0-BUILD_ID';
const NAVIGATION_TIMEOUT = 2500;

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', event => event.waitUntil((async () => {
  for (const key of await caches.keys()) if (key.startsWith('dash-m0-') && key !== CACHE) await caches.delete(key);
  await self.clients.claim();
})()));

self.addEventListener('message', event => {
  if (!event.data?.keep) return;
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await Promise.all(event.data.keep.map(async url => {
      if (await cache.match(url)) return;
      const response = await fetch(url);
      if (response.ok) await cache.put(url, response);
    }));
    event.source?.postMessage('kept');
  })());
});

const fromNetwork = async (request, key) => {
  const response = await fetch(request);
  if (response.ok) (await caches.open(CACHE)).put(key, response.clone());
  return response;
};

self.addEventListener('fetch', event => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== location.origin) return;

  // Pages prefer the network so a new build is picked up, then fall back.
  if (request.mode === 'navigate') {
    const key = new URL('./', self.registration.scope).href;
    event.respondWith((async () => {
      const cached = await caches.match(key);
      const live = fromNetwork(request, key);
      if (!cached) return live;
      const timeout = new Promise(resolve => setTimeout(() => resolve(cached), NAVIGATION_TIMEOUT));
      return Promise.race([live.catch(() => cached), timeout]);
    })());
    return;
  }
  event.respondWith(caches.match(request).then(hit => hit ?? fetch(request)));
});
