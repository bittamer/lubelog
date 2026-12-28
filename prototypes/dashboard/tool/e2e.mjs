// Behaviour checks in a real browser engine. Cases run in parallel in separate contexts.
// [ENGINE=webkit] node tool/e2e.mjs http://localhost:8080
import assert from 'node:assert/strict';
import { engine, launch, ready } from './browser.mjs';

const base = process.argv[2];
const browser = await launch();
const phone = { viewport: { width: 393, height: 852 }, deviceScaleFactor: 2, hasTouch: true, ...(engine === 'firefox' ? {} : { isMobile: true }) };

async function open(context, query = 'nosw') {
  const page = await context.newPage();
  page.setDefaultTimeout(15000);
  page.problems = [];
  page.origins = new Set();
  page.on('pageerror', e => page.problems.push(String(e)));
  page.on('console', m => { if (m.type() === 'error') page.problems.push(m.text()); });
  page.on('request', r => { if (r.url().startsWith('http')) page.origins.add(new URL(r.url()).origin); });
  await page.goto(`${base}/?${query}`);
  await ready(page);
  return page;
}
// Flutter builds its accessibility tree on request. Tests then use the same roles a screen reader sees.
const semantics = page => page.locator('flt-semantics-placeholder').dispatchEvent('click').then(() => page.waitForTimeout(300));
const color = page => page.evaluate(() => document.querySelector('meta[name=theme-color]').content);
const button = (page, name) => page.getByRole('button', { name });
const settled = page => page.waitForTimeout(450);

const cases = {
  'loads without errors or third-party requests': async c => {
    const page = await open(c);
    assert.deepEqual(page.problems, []);
    assert.deepEqual([...page.origins], [new URL(base).origin]);
    const load = await page.evaluate(() => JSON.parse(proto.loadReport()));
    return `${load.app}, ${load.renderer}`;
  },
  'Back closes a sheet, then returns to All vehicles': async c => {
    const page = await open(c);
    await semantics(page);
    await button(page, /All vehicles/).first().click();
    await settled(page);
    await button(page, /Yamaha XSR 155/).click();
    await settled(page);
    await page.getByRole('button', { name: /Engine oil and filter, 258 km left/ }).waitFor();
    await button(page, 'Add').click();
    await settled(page);
    await page.getByText('Odometer reading').waitFor();
    await page.goBack();
    await page.getByText('Odometer reading').waitFor({ state: 'detached' });
    await button(page, /Engine oil and filter, 258 km left/).waitFor();
    await page.goBack();
    await button(page, /All vehicles/).first().waitFor();
  },
  'month selection updates the total': async c => {
    const page = await open(c);
    await semantics(page);
    const oct = button(page, /^Oct, Rp 3\.410\.000/);
    await oct.scrollIntoViewIfNeeded();
    await oct.click();
    await settled(page);
    await page.getByText('Rp 3.410.000').first().waitFor();
  },
  'theme choice survives a reload': async c => {
    const page = await open(c);
    await semantics(page);
    await button(page, 'Prototype settings').click();
    await settled(page);
    await button(page, 'Theme, Light').click();
    await settled(page);
    assert.equal(await color(page), '#eef0f1');
    await page.reload();
    await ready(page);
    assert.equal(await color(page), '#eef0f1');
  },
  'system theme follows the device while open': async c => {
    const page = await open(c);
    for (const [scheme, expected] of [['dark', '#161616'], ['light', '#eef0f1'], ['dark', '#161616']]) {
      await page.emulateMedia({ colorScheme: scheme });
      await page.waitForFunction(e => document.querySelector('meta[name=theme-color]').content === e, expected, { timeout: 5000 });
    }
  },
  'reduced motion skips the vehicle transition': async c => {
    const result = {};
    for (const reducedMotion of ['reduce', 'no-preference']) {
      const page = await c.newPage();
      await page.emulateMedia({ reducedMotion });
      await page.goto(`${base}/?nosw&theme=dark`);
      await ready(page);
      await semantics(page);
      await button(page, 'Add').click();
      // Sample the sheet's own frames: with motion it is drawn at several heights.
      result[reducedMotion] = await page.evaluate(() => new Promise(done => {
        const seen = new Set();
        const start = performance.now();
        (function tick() {
          const node = [...document.querySelectorAll('flt-semantics')].find(n => n.textContent === 'Odometer reading' || n.getAttribute('aria-label')?.includes('Odometer reading'));
          if (node) seen.add(Math.round(node.getBoundingClientRect().top));
          performance.now() - start < 500 ? requestAnimationFrame(tick) : done(seen.size);
        })();
      }));
      await page.close();
    }
    assert.equal(result.reduce, 1, JSON.stringify(result));
    return `sheet positions drawn: ${result.reduce} reduced, ${result['no-preference']} normal`;
  },
  'the loading screen stays until the dashboard is visible': async c => {
    const page = await c.newPage();
    await page.goto(`${base}/?nosw&theme=dark`);
    await page.waitForFunction(() => !document.getElementById('boot'));
    const png = await page.screenshot();
    // A blank page compresses to under 20 KB at this size. The dashboard is over 60 KB.
    assert.ok(png.length > 60000, `blank after loading, ${png.length} bytes`);
  },
  'opens offline after one visit': async c => {
    const page = await open(c, '');
    await page.waitForFunction(() => window.proto_offlineReady, null, { timeout: 30000 });
    await c.setOffline(true);
    await page.goto(`${base}/`);
    await ready(page);
    const load = await page.evaluate(() => JSON.parse(proto.loadReport()));
    assert.equal(load.source, 'service worker');
    return `visible after ${load.visibleMs} ms`;
  },
  'a failed download explains itself and offers a retry': async c => {
    const page = await c.newPage();
    await page.route(/main\.dart/, r => r.abort());
    await page.goto(`${base}/?nosw`);
    await page.getByRole('button', { name: 'Try again' }).waitFor({ timeout: 15000 });
  },
};

let failed = 0;
const results = await Promise.all(Object.entries(cases).map(async ([name, run]) => {
  const context = await browser.newContext(phone);
  try {
    const note = await run(context);
    return `pass  ${name}${note ? ` (${note})` : ''}`;
  } catch (e) {
    failed++;
    return `FAIL  ${name}\n      ${String(e.message).split('\n').slice(0, 6).join('\n      ')}`;
  } finally {
    await context.close();
  }
}));
console.log(`${engine} ${browser.version()}\n${results.join('\n')}`);
await browser.close();
process.exit(failed ? 1 : 0);
