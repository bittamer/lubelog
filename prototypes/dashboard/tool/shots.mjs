// Captures themes, widths, states and transitions in parallel.
// [ENGINE=webkit] node tool/shots.mjs http://localhost:8080 evidence/screens [scene-name-filter]
import { mkdirSync } from 'node:fs';
import { launch, ready } from './browser.mjs';

const [base, out, filter = '.'] = process.argv.slice(2);
mkdirSync(out, { recursive: true });
const browser = await launch();
const problems = [];

const scenes = [];
for (const theme of ['dark', 'light']) {
  scenes.push([`overview-${theme}`, `theme=${theme}`, 402, 1640]);
  scenes.push([`vehicle-${theme}`, `theme=${theme}&vehicle=xsr`, 402, 1840]);
  for (const width of [280, 320, 360, 430]) {
    scenes.push([`overview-${theme}-${width}`, `theme=${theme}`, width, 1700]);
    scenes.push([`vehicle-${theme}-${width}`, `theme=${theme}&vehicle=xsr`, width, 1900]);
  }
}
scenes.push(['avanza-dark', 'theme=dark&vehicle=avanza', 402, 1840], ['overdue-vehicle-dark', 'theme=dark&vehicle=vario', 402, 1840],
  ['sparse-light', 'theme=light&data=sparse', 402, 844], ['sparse-dark', 'theme=dark&data=sparse', 402, 844],
  ['error-dark', 'theme=dark&data=failed', 402, 844], ['landscape-dark', 'theme=dark', 844, 390], ['tablet-light', 'theme=light', 1024, 768],
  ['system-dark', '', 402, 844, { colorScheme: 'dark' }], ['system-light', '', 402, 844, { colorScheme: 'light' }]);

async function capture([name, query, width, height, extra = {}]) {
  const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 2, serviceWorkers: 'block', ...extra });
  const page = await context.newPage();
  page.on('console', m => { if (m.type() === 'error') problems.push(`${name}: ${m.text()}`); });
  page.on('pageerror', e => problems.push(`${name}: ${e}`));
  await page.goto(`${base}/?nosw&${query}`);
  await ready(page);
  const png = await page.screenshot({ path: `${out}/${name}.png` });
  // A page of flat colour compresses to a few kilobytes at this size.
  if (png.length < 30000) problems.push(`${name}: blank capture, ${png.length} bytes`);
  await context.close();
}

// Four at a time keeps memory use modest.
const queue = scenes.filter(([name]) => new RegExp(filter).test(name));
const count = queue.length;
await Promise.all(Array.from({ length: 4 }, async () => { while (queue.length) await capture(queue.shift()); }));
await browser.close();
console.log(`${count} scenes, ${problems.length} console problems`);
for (const p of new Set(problems)) console.log(p);
