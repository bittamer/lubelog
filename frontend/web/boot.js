// The loading screen. It matches the saved theme and language, stays until Flutter's pixels are
// really on screen, and says so when the app cannot start. Then it keeps the app for offline
// launches. lib/app/platform/page_web.dart uses window.odx.
window.odx = (() => {
  const COLORS = { dark: '#161616', light: '#eef0f1' };
  const TEXT = {
    en: { start: 'Starting Odometrix', slow: 'This is taking longer than usual.', failed: 'Odometrix didn’t load. Check your connection.', retry: 'Try again' },
    id: { start: 'Memulai Odometrix', slow: 'Ini lebih lama dari biasanya.', failed: 'Odometrix tidak dapat dimuat. Periksa koneksi Anda.', retry: 'Coba lagi' },
  };
  let firstFrame = 0;

  function paintPage(theme, language) {
    document.documentElement.lang = language;
    document.documentElement.classList.toggle('light', theme === 'light');
    document.querySelector('meta[name=theme-color]').content = COLORS[theme];
  }

  function read(name) {
    try { return localStorage.getItem('odx.' + name); } catch { return null; }
  }

  function write(name, value) {
    try { localStorage.setItem('odx.' + name, value); } catch { /* Storage can be blocked. The choice then lasts one visit. */ }
  }

  function forget(name) {
    try { localStorage.removeItem('odx.' + name); } catch { /* Nothing was kept either. */ }
  }

  function timeZone() {
    try { return Intl.DateTimeFormat().resolvedOptions().timeZone ?? null; } catch { return null; }
  }

  // The same order as LanguageController in lib/app/preferences.dart.
  const language = [read('language'), ...navigator.languages].map(tag => tag?.split('-')[0]).find(tag => tag in TEXT) ?? 'en';
  const text = TEXT[language];
  const saved = read('theme');
  const systemLight = matchMedia('(prefers-color-scheme: light)').matches;
  paintPage(saved === 'light' || (saved !== 'dark' && systemLight) ? 'light' : 'dark', language);

  const retry = document.getElementById('boot-retry');
  retry.textContent = text.retry;
  document.getElementById('boot-text').textContent = text.start;
  retry.addEventListener('click', () => location.reload());

  function say(message) {
    if (firstFrame) return;
    document.getElementById('boot-text').textContent = message;
    retry.hidden = false;
  }
  const failed = () => say(text.failed);

  // Flutter's loader never settles when the dart2js script fails to download, which is the path
  // Safari and Firefox take. Script errors do not bubble, so listen while they are captured.
  addEventListener('error', e => { if (e.target?.tagName === 'SCRIPT') failed(); }, true);
  addEventListener('unhandledrejection', failed);
  setTimeout(() => say(text.slow), 30000);

  // Threaded Skwasm reports its first frame before the canvas reaches the screen.
  async function untilVisible() {
    if (!window.crossOriginIsolated || !performance.getEntriesByType('resource').some(r => r.name.includes('skwasm'))) return;
    const probe = Object.assign(document.createElement('canvas'), { width: 1, height: 1 })
      .getContext('2d', { willReadFrequently: true });
    const canvases = root => [...root.querySelectorAll('*')].flatMap(n => [
      ...(n.tagName === 'CANVAS' ? [n] : []), ...(n.shadowRoot ? canvases(n.shadowRoot) : [])]);
    while (performance.now() - firstFrame < 3000) {
      for (const canvas of canvases(document)) {
        try { probe.drawImage(canvas, 0, 0, 1, 1); } catch { /* Not presented yet. */ }
      }
      if (probe.getImageData(0, 0, 1, 1).data[3] > 0) return;
      await new Promise(requestAnimationFrame);
    }
  }

  // Leave the service worker until the app is running, so it never competes with a first launch.
  async function keepForOffline() {
    if (!navigator.serviceWorker) return;
    const registration = await navigator.serviceWorker.register('sw.js', { updateViaCache: 'none' });
    const replace = worker => {
      const ready = () => { if (worker.state === 'installed' && registration.active) worker.postMessage({ activate: true }); };
      worker.addEventListener('statechange', ready);
      ready();
    };
    // The browser looks for an update by itself on every launch, and may be ahead of this.
    for (const worker of [registration.installing, registration.waiting]) if (worker) replace(worker);
    registration.addEventListener('updatefound', () => replace(registration.installing));
    const { active } = await navigator.serviceWorker.ready;
    // Only the worker of this very build knows these files. The one it replaces has to fall idle
    // first, and a message to it can hold up the change for good.
    (registration.installing ?? registration.waiting ?? active).postMessage({ keep: performance.getEntriesByType('resource').map(entry => entry.name).filter(name => name.startsWith(location.origin)) });
  }

  addEventListener('flutter-first-frame', async () => {
    firstFrame = performance.now();
    await untilVisible();
    document.getElementById('boot')?.remove();
    keepForOffline().catch(error => console.warn('Odometrix will not open offline.', error));
  }, { once: true });

  return { failed, forget, paintPage, read, timeZone, write };
})();
