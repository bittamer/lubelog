// Load, rendering and installed-launch measurements in Chromium. Runs stay sequential so they don't skew each other.
// node tool/measure.mjs load|render|install <isolated origin> [<origin served with --no-isolation> [<renderer>]]
import { mkdtempSync, rmSync } from 'node:fs';
import { cpus, tmpdir } from 'node:os';
import { join } from 'node:path';
import { launch, median, playwright, ready } from './browser.mjs';

const [section, base, plain, only] = process.argv.slice(2);
const args = ['--enable-gpu', '--use-angle=gl-egl', '--ignore-gpu-blocklist'];
const phone = { viewport: { width: 393, height: 852 }, deviceScaleFactor: 2.75, isMobile: true, hasTouch: true, colorScheme: 'dark' };
// DevTools "Fast 4G" and a 4x main-thread slowdown.
const FAST_4G = { offline: false, latency: 165, downloadThroughput: 9e6 * .9 / 8, uploadThroughput: 1.5e6 * .9 / 8 };
const pause = ms => new Promise(done => setTimeout(done, ms));
const ticks = () => cpus().reduce((a, { times: t }) => ({ idle: a.idle + t.idle, all: a.all + t.idle + t.user + t.sys + t.nice + t.irq }), { idle: 0, all: 0 });
const idleSince = from => { const now = ticks(); return Math.round((now.idle - from.idle) / (now.all - from.all) * 100); };
// Other work on this computer skews timings. Wait up to 15 s for it to go quiet and report how idle it was.
async function quiet() {
  let idle = 0;
  for (let i = 0; i < 15; i++) {
    const from = ticks();
    await pause(1000);
    idle = idleSince(from);
    if (idle >= 75) break;
  }
  return idle;
}
const report = page => page.evaluate(() => JSON.parse(proto.loadReport()));
const summary = rows => ({
  visibleMs: median(rows.map(r => r.visibleMs)),
  range: [Math.min(...rows.map(r => r.visibleMs)), Math.max(...rows.map(r => r.visibleMs))],
  firstFrameEventMs: median(rows.map(r => r.firstFrameMs)),
  splashMs: median(rows.map(r => r.splashMs ?? 0)),
  transferKB: rows[0].transferKB, decodedKB: rows[0].decodedKB, source: rows[0].source, hostIdle: Math.min(...rows.map(r => r.idle)),
});
const print = (name, value) => console.log(JSON.stringify({ name, ...value }));

async function throttled(context, cpu, network) {
  const page = await context.newPage();
  const cdp = await context.newCDPSession(page);
  if (cpu > 1) await cdp.send('Emulation.setCPUThrottlingRate', { rate: cpu });
  if (network) await cdp.send('Network.emulateNetworkConditions', network);
  return page;
}

if (section === 'load') {
  const browser = await launch({ args });
  for (const [profile, cpu, network, runs] of [['desktop', 1, null, 3], ['phone-like', 4, FAST_4G, 5]]) {
    for (const [renderer, query] of [['dart2wasm + Skwasm', ''], ['dart2js + CanvasKit', '&renderer=canvaskit']]) {
      const cold = [], warm = [];
      let attempts = 0;
      // Discard a pair when other work kept the host busy during either load.
      for (; attempts < runs * 4 && cold.length < runs; attempts++) {
        // A new context has an empty cache and no service worker.
        const context = await browser.newContext(phone);
        const pair = [];
        for (const state of ['cold', 'warm']) {
          await quiet();
          const page = await throttled(context, cpu, network);
          const from = ticks();
          await page.goto(`${base}/?x${query}`);
          await ready(page);
          pair.push({ ...(await report(page)), idle: idleSince(from) });
          if (state === 'cold') await page.waitForFunction(() => window.proto_offlineReady, null, { timeout: 60000 });
          await page.close();
        }
        await context.close();
        if (pair.every(r => r.idle >= 60)) { cold.push(pair[0]); warm.push(pair[1]); }
      }
      if (!cold.length) print('load', { profile, renderer, attempts, error: 'host never quiet' });
      else print('load', { profile, renderer, cold: summary(cold), warm: summary(warm), runs: cold.length, attempts });
    }
  }
  await browser.close();
} else if (section === 'render') {
  const browser = await launch({ args });
  const targets = [
    ['Skwasm, threaded', `${base}/?check=1&nosw`],
    ['Skwasm, one thread', `${plain}/?check=1&nosw`],
    ['CanvasKit', `${base}/?check=1&nosw&renderer=canvaskit`],
  ].filter(([name]) => !only || name === only);
  for (const [renderer, url] of targets) {
    // Keep the attempt with the most idle host for each interaction. The choice never looks at the result.
    const best = new Map();
    let attempts = 0;
    while (attempts < 4 && (!best.size || [...best.values()].some(p => p.hostIdle < 70))) {
      attempts++;
      await quiet();
      const context = await browser.newContext(phone);
      const page = await throttled(context, 4, null);
      const samples = [];
      let last = ticks();
      const timer = setInterval(() => { samples.push({ at: Date.now(), idle: idleSince(last) }); last = ticks(); }, 250);
      await page.goto(url);
      await page.waitForFunction(() => window.proto_rendering, null, { timeout: 120000 });
      clearInterval(timer);
      const actual = (await report(page)).renderer;
      if (actual !== renderer) throw new Error(`Expected ${renderer}, got ${actual}`);
      for (const { startedAt, ...phase } of (await page.evaluate(() => window.proto_rendering)).phases) {
        const length = phase.browserFrames / phase.fps * 1000;
        const during = samples.filter(s => s.at > startedAt && s.at <= startedAt + length + 250).map(s => s.idle);
        phase.hostIdle = Math.round(during.reduce((a, b) => a + b, 0) / Math.max(during.length, 1));
        if (!(best.get(phase.name)?.hostIdle >= phase.hostIdle)) best.set(phase.name, phase);
      }
      await context.close();
    }
    print('render', { renderer, cpuSlowdown: 4, viewport: '393x852', dpr: 2.75, attempts, phases: [...best.values()] });
  }
  await browser.close();
} else if (section === 'install') {
  // A throwaway home keeps the installed app out of the real desktop.
  const home = mkdtempSync(join(tmpdir(), 'dash-install-'));
  const env = { ...process.env, HOME: home, XDG_DATA_HOME: `${home}/data`, XDG_CONFIG_HOME: `${home}/config` };
  const context = await playwright.chromium.launchPersistentContext(join(home, 'profile'), {
    executablePath: process.env.CHROMIUM ?? '/usr/bin/chromium', headless: false, args: ['--headless=new', ...args], env, viewport: null });
  try {
    const url = `${base}/`;
    const browser = await context.browser()?.newBrowserCDPSession() ?? await context.newCDPSession(context.pages()[0]);
    const first = context.pages()[0];
    await first.goto(url);
    await ready(first);
    await first.waitForFunction(() => window.proto_offlineReady, null, { timeout: 30000 });
    await browser.send('PWA.install', { manifestId: url, installUrlOrBundleUrl: url });
    await browser.send('PWA.changeAppUserSettings', { manifestId: url, displayMode: 'standalone' });
    const clear = async () => {
      const page = await context.newPage();
      const cdp = await context.newCDPSession(page);
      await cdp.send('Network.clearBrowserCache');
      await cdp.send('Storage.clearDataForOrigin', { origin: base, storageTypes: 'cache_storage,service_workers,local_storage' });
      await page.close();
    };
    const settle = page => page.waitForFunction(() => window.proto_offlineReady, null, { timeout: 30000 });
    const opened = {
      browser: async () => { const page = await context.newPage(); await page.goto(url); return page; },
      installed: async () => {
        const [page] = await Promise.all([context.waitForEvent('page'), browser.send('PWA.launch', { manifestId: url })]);
        return page;
      },
    };
    const rows = {};
    for (let i = 0; i < 5; i++) {
      for (const [mode, open] of Object.entries(opened)) {
        await clear();
        for (const state of ['cold', 'warm']) {
          await quiet();
          const from = ticks();
          const page = await open();
          await ready(page);
          const idle = idleSince(from);
          await settle(page);
          const row = { ...(await report(page)), idle };
          if (row.launch !== mode) throw new Error(`Expected a launch in ${mode} mode, got ${row.launch}`);
          (rows[`${mode} ${state}`] ??= []).push(row);
          await page.close();
        }
      }
    }
    for (const [name, r] of Object.entries(rows)) print('launch', { mode: name, ...summary(r), runs: r.length });
  } finally {
    await context.close();
    rmSync(home, { recursive: true, force: true });
  }
}
