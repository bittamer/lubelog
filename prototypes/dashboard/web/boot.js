// Browser hooks for the prototype. lib/platform_web.dart calls into this object.
window.proto = (() => {
  const params = new URLSearchParams(location.search);
  const standalone = matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  const controlled = !!navigator.serviceWorker?.controller;
  let firstFrame = 0, visible = 0, gaps = [], sampling = 0;

  const read = key => { try { return localStorage.getItem('proto.' + key); } catch { return null; } };
  const write = (key, value) => { try { localStorage.setItem('proto.' + key, value); } catch { /* private mode */ } };

  // Match the loading screen to the saved theme before Flutter draws.
  const theme = params.get('theme') ?? read('theme');
  const light = theme === 'light' || (theme !== 'dark' && matchMedia('(prefers-color-scheme: light)').matches);
  document.documentElement.classList.toggle('light', light);

  function themeColor(css) {
    document.querySelector('meta[name=theme-color]').content = css;
    document.documentElement.style.background = document.body.style.background = css;
  }
  themeColor(light ? '#eef0f1' : '#161616');

  function failed() {
    if (firstFrame) return;
    document.getElementById('boot-text').innerHTML =
      'The dashboard didn’t load. Check your connection.<br><br><button onclick="location.reload()">Try again</button>';
  }

  // Flutter's loader stays pending when the dart2js script fails to download,
  // which is the path Safari and Firefox take. Script errors don't bubble.
  addEventListener('error', e => { if (e.target?.tagName === 'SCRIPT') failed(); }, true);

  function report() {
    const nav = performance.getEntriesByType('navigation')[0];
    const res = performance.getEntriesByType('resource').filter(r => !r.name.includes('/__metrics'));
    const all = [nav, ...res];
    const sum = key => Math.round(all.reduce((a, r) => a + (r[key] || 0), 0) / 1024);
    const has = s => res.some(r => r.name.includes(s));
    const paint = performance.getEntriesByName('first-contentful-paint')[0];
    const transferKB = sum('transferSize');
    return {
      launch: standalone ? 'installed' : 'browser',
      source: controlled ? 'service worker' : transferKB > 100 ? 'network' : 'HTTP cache',
      renderer: has('skwasm') ? (window.crossOriginIsolated ? 'Skwasm, threaded' : 'Skwasm, one thread') : 'CanvasKit',
      app: has('.wasm') && has('main.dart') && res.some(r => /main\.dart.*\.(wasm|mjs)/.test(r.name)) ? 'dart2wasm' : 'dart2js',
      htmlMs: Math.round(nav.responseEnd),
      splashMs: paint ? Math.round(paint.startTime) : null,
      firstFrameMs: Math.round(firstFrame),
      visibleMs: Math.round(visible),
      transferKB,
      decodedKB: sum('decodedBodySize'),
      requests: all.length,
      otherOrigins: [...new Set(res.map(r => new URL(r.name).origin).filter(o => o !== location.origin))],
      viewport: `${innerWidth}x${innerHeight}`,
      dpr: devicePixelRatio,
      cores: navigator.hardwareConcurrency,
      agent: navigator.userAgent,
    };
  }

  function publish(name, json) {
    window['proto_' + name] = JSON.parse(json);
    // tool/serve.mjs writes these to its --log file. Other servers just return 404.
    fetch('__metrics', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ name, ...JSON.parse(json), load: report() }),
    }).catch(() => {});
  }

  // With threaded Skwasm the first-frame event can fire a few hundred
  // milliseconds before the worker's canvas reaches the screen. Hold the loading
  // screen until that canvas has pixels, so the page never goes blank.
  async function untilVisible() {
    if (!window.crossOriginIsolated || !performance.getEntriesByType('resource').some(r => r.name.includes('skwasm'))) return;
    const probe = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true });
    const canvases = root => [...root.querySelectorAll('*')].flatMap(n => [
      ...(n.tagName === 'CANVAS' ? [n] : []), ...(n.shadowRoot ? canvases(n.shadowRoot) : [])]);
    while (performance.now() - firstFrame < 3000) {
      for (const canvas of canvases(document)) {
        try { probe.drawImage(canvas, 0, 0, 1, 1); } catch { /* not presented yet */ }
      }
      if (probe.getImageData(0, 0, 1, 1).data[3] > 0) return;
      await new Promise(requestAnimationFrame);
    }
  }

  addEventListener('flutter-first-frame', async () => {
    firstFrame = performance.now();
    await untilVisible();
    visible = performance.now();
    document.getElementById('boot')?.remove();
    setTimeout(() => publish('load', '{}'), 500);
    if (!navigator.serviceWorker || params.has('nosw')) return;
    navigator.serviceWorker.register('sw.js').then(() => navigator.serviceWorker.ready).then(reg => {
      // Keep only the files this browser used. The other renderer stays out of storage.
      const urls = performance.getEntriesByType('resource').map(r => r.name)
        .filter(u => u.startsWith(location.origin) && !u.includes('/__metrics') && !u.endsWith('/sw.js'));
      reg.active.postMessage({ keep: [...new Set([new URL('./', location.href).href, new URL('manifest.json', location.href).href, ...urls])] });
    }).catch(() => {});
  });
  navigator.serviceWorker?.addEventListener('message', e => {
    if (e.data === 'kept') window.proto_offlineReady = true;
  });

  return {
    read, write, themeColor, failed, publish,
    loadReport: () => JSON.stringify(report()),
    startCadence() {
      gaps = [];
      let last = 0;
      const run = ++sampling;
      const tick = now => {
        if (run !== sampling) return;
        if (last) gaps.push(now - last);
        last = now;
        requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
    },
    stopCadence() {
      sampling++;
      return JSON.stringify(gaps);
    },
  };
})();
