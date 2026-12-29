// The loading screen. It matches the saved theme, stays until Flutter's pixels are really on
// screen, and says so when the app cannot start. lib/app/platform/page_web.dart uses window.odx.
window.odx = (() => {
  const KEY = 'odx.theme';
  const COLORS = { dark: '#161616', light: '#eef0f1' };
  let firstFrame = 0;

  function paintPage(theme) {
    document.documentElement.classList.toggle('light', theme === 'light');
    document.querySelector('meta[name=theme-color]').content = COLORS[theme];
  }

  function readTheme() {
    try { return localStorage.getItem(KEY); } catch { return null; }
  }

  function writeTheme(value) {
    try { localStorage.setItem(KEY, value); } catch { /* Storage can be blocked. The choice then lasts one visit. */ }
  }

  const saved = readTheme();
  const systemLight = matchMedia('(prefers-color-scheme: light)').matches;
  paintPage(saved === 'light' || (saved !== 'dark' && systemLight) ? 'light' : 'dark');

  const retry = document.getElementById('boot-retry');
  retry.addEventListener('click', () => location.reload());

  function say(text) {
    if (firstFrame) return;
    document.getElementById('boot-text').textContent = text;
    retry.hidden = false;
  }
  const failed = () => say('Odometrix didn’t load. Check your connection.');

  // Flutter's loader never settles when the dart2js script fails to download, which is the path
  // Safari and Firefox take. Script errors do not bubble, so listen while they are captured.
  addEventListener('error', e => { if (e.target?.tagName === 'SCRIPT') failed(); }, true);
  addEventListener('unhandledrejection', failed);
  setTimeout(() => say('This is taking longer than usual.'), 30000);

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

  addEventListener('flutter-first-frame', async () => {
    firstFrame = performance.now();
    await untilVisible();
    document.getElementById('boot')?.remove();
  }, { once: true });

  return { failed, paintPage, readTheme, writeTheme };
})();
