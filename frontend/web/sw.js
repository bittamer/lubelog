// Keeps one build of the app shell for offline launches. tools/build-web.sh fills in the build id
// and the file list after it has renamed the renderer directory. API answers are never stored here.
const BUILD = '__BUILD__';
const FILES = new Set(['__FILES__']);

const PREFIX = 'odx-shell-';
const CACHE = PREFIX + BUILD;
const SCOPE = self.registration.scope;
const SHELL = ''; // index.html, under the address people open
const NAVIGATION_TIMEOUT = 2500;

// The compiled app and its renderer come in two versions of several megabytes each. A browser needs
// one of them, and the page reports which.
const PER_BROWSER = /^(canvaskit-|main\.dart\.)/;
// Pages Django answers itself.
// "auth" and "signed-out" are steps of a provider sign-in, listed in
// backend/apps/accounts/urls.py. The app must never stand in for them.
const SERVER_PAGE = /^(api|admin|auth|print|signed-out)([/?]|$)/;

const nameOf = address => address.slice(SCOPE.length);
// The same file in another build, without its content hash.
const lasting = file => file.replace(/^canvaskit-[0-9a-f]{40}/, 'canvaskit').replace(/\.[0-9a-f]{8}(?=\.)/, '');
const shellCaches = async () => (await caches.keys()).filter(key => key.startsWith(PREFIX));

async function keep(files) {
  const cache = await caches.open(CACHE);
  await Promise.all(files.filter(file => FILES.has(file)).map(async file => {
    const address = SCOPE + file;
    if (await cache.match(address)) return;
    const response = await fetch(address, { cache: 'no-cache' });
    if (!response.ok) throw new Error(`${response.status} for ${address}`);
    await cache.put(address, response);
  }));
}

self.addEventListener('install', event => event.waitUntil((async () => {
  // An update fetches the same renderer the previous build used, so it can launch offline at once.
  const used = new Set();
  for (const key of await shellCaches()) {
    for (const request of await (await caches.open(key)).keys()) used.add(lasting(nameOf(request.url)));
  }
  await keep([...FILES].filter(file => !PER_BROWSER.test(file) || used.has(lasting(file))));
})()));

self.addEventListener('activate', event => event.waitUntil((async () => {
  for (const key of await shellCaches()) if (key !== CACHE) await caches.delete(key);
  await self.clients.claim();
})()));

self.addEventListener('message', event => {
  // Sent once a page has started, so an update never replaces files halfway through a launch.
  if (event.data?.activate) self.skipWaiting();
  if (event.data?.keep) event.waitUntil(keep(event.data.keep.map(nameOf)));
});

const kept = async file => (await caches.open(CACHE)).match(SCOPE + file, { ignoreVary: true });

// The server's page names the files of its own build, so a new release appears at the next online
// launch. The kept page takes over when the server is slow or out of reach.
async function page(request) {
  const live = fetch(request);
  const shell = await kept(SHELL);
  if (!shell) return live;
  let timer;
  const slow = new Promise(resolve => { timer = setTimeout(resolve, NAVIGATION_TIMEOUT, shell); });
  try {
    return await Promise.race([live.catch(() => shell), slow]);
  } finally {
    clearTimeout(timer);
  }
}

self.addEventListener('fetch', event => {
  const { request } = event;
  if (request.method !== 'GET' || !request.url.startsWith(SCOPE)) return;
  const file = nameOf(request.url);
  if (request.mode === 'navigate') {
    if (!SERVER_PAGE.test(file)) event.respondWith(page(request));
  } else if (FILES.has(file)) {
    event.respondWith(kept(file).then(hit => hit ?? fetch(request)));
  }
});
