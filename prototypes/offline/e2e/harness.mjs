import { createHash, randomBytes } from 'node:crypto';
import { crc32, deflateSync } from 'node:zlib';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test as base, expect, chromium, firefox, webkit } from '@playwright/test';
import { startServer } from '../server/server.mjs';

const webRoot = path.resolve(import.meta.dirname, '../build/web');
const engines = { chromium, firefox, webkit };

/** One device: a browser profile on disk plus the server it talks to. */
class Device {
  constructor(engine, executablePath, directory) {
    Object.assign(this, { engine, executablePath, directory, profile: path.join(directory, 'profile') });
  }

  async startServer(options = {}) {
    this.serverOptions = { ...this.serverOptions, ...options };
    this.server = await startServer({
      dataDir: path.join(this.directory, 'server'), webRoot, port: this.port, ...this.serverOptions,
    });
    this.port = this.server.port;
    this.origin = this.server.origin;
  }

  async stopServer() {
    await this.server?.stop();
    this.server = undefined;
  }

  async launch({ preferences, serviceWorkers } = {}) {
    if (this.engine === 'firefox') {
      // Playwright's own option applies too late for the quota manager.
      mkdirSync(this.profile, { recursive: true });
      const lines = Object.entries(preferences ?? {}).map(([k, v]) => `user_pref(${JSON.stringify(k)}, ${JSON.stringify(v)});`);
      writeFileSync(path.join(this.profile, 'user.js'), lines.join('\n'));
    }
    this.context = await engines[this.engine].launchPersistentContext(this.profile, {
      executablePath: this.executablePath, viewport: { width: 420, height: 900 }, serviceWorkers,
    });
    this.context.setDefaultTimeout(15_000);
    this.externalRequests = [];
    this.context.on('request', (request) => {
      const url = new URL(request.url());
      if (/^https?:$/.test(url.protocol) && url.hostname !== 'localhost') this.externalRequests.push(request.url());
    });
    this.page = this.context.pages()[0] ?? (await this.context.newPage());
  }

  /** Closes every browser process and starts a new one on the same profile. */
  async restartBrowser({ kill = false, ...options } = {}) {
    if (kill) {
      // No shutdown handlers run, as when the OS reclaims the browser.
      const closed = this.context.waitForEvent('close');
      execFileSync('pkill', ['-9', '-f', this.profile]);
      await closed;
    } else {
      await this.context.close();
    }
    await this.launch(options);
  }

  async open(query = '', page = this.page) {
    await page.goto(`${this.origin}/?${query}`);
    await this.ready(page);
  }

  async ready(page = this.page) {
    await expect(page.getByRole('button', { name: 'Save reading' })).toBeAttached({ timeout: 20_000 });
    await expect(page.getByText(/^Pending: \d+/)).toBeAttached();
  }

  async waitUntilOfflineReady() {
    await this.page.evaluate(() => navigator.serviceWorker.ready);
    await this.page.waitForFunction(() => navigator.serviceWorker.controller !== null);
  }

  async press(name, page = this.page) {
    await page.getByRole('button', { name }).click();
  }

  async attachReceipt(buffer, page = this.page, name = 'Take receipt photo') {
    const chooser = page.waitForEvent('filechooser');
    await this.press(name, page);
    const input = await chooser;
    const camera = name === 'Take receipt photo';
    expect(await input.element().getAttribute('capture')).toBe(camera ? 'environment' : null);
    await input.setFiles({ name: 'receipt.png', mimeType: 'image/png', buffer });
    await expect(page.getByText(`Receipt attached: ${buffer.length} bytes`)).toBeAttached();
  }

  async type(label, value, page = this.page) {
    const field = page.getByRole('textbox', { name: label, exact: true });
    // Flutter swaps the DOM input when it gains focus, which can drop early text.
    await expect(async () => {
      await field.click();
      await field.fill(value);
      await expect(field).toHaveValue(value, { timeout: 1000 });
    }).toPass();
  }

  /** Presses save and waits until that save has succeeded or failed. */
  async save(page = this.page) {
    const finished = () => page.evaluate(() => globalThis.prototypeFinishedSaves ?? 0);
    const before = await finished();
    await this.press('Save reading', page);
    await expect.poll(finished, { timeout: 20_000 }).toBe(before + 1);
  }

  async screenshot(name) {
    await this.page.waitForTimeout(500); // Let the canvas catch up with the semantics tree.
    await this.page.screenshot({ path: `test-results/screenshots/${name}-${this.engine}.png` });
  }

  state(page = this.page) {
    return page.evaluate(async () => JSON.parse(await globalThis.prototypeState()));
  }
}

export const saved = (page) => page.getByText('Saved on this device');
export const notSaved = (page) => page.getByText('Not saved.');

export const test = base.extend({
  device: async ({}, use, testInfo) => {
    const directory = mkdtempSync(path.join(os.tmpdir(), 'odometrix-offline-'));
    const device = new Device(testInfo.project.name, testInfo.project.metadata.executablePath, directory);
    try {
      await device.startServer();
      await device.launch();
      await use(device);
    } finally {
      await device.context?.close().catch(() => {});
      await device.stopServer();
      rmSync(directory, { recursive: true, force: true });
    }
  },
});
export { expect };

/** A decodable PNG of random pixels, so its size cannot be compressed away. */
export function noisePng(side) {
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(data.length, 0);
    body.copy(out, 4);
    out.writeUInt32BE(crc32(body), body.length + 4);
    return out;
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(side, 0);
  header.writeUInt32BE(side, 4);
  header.set([8, 2, 0, 0, 0], 8);
  const row = side * 3 + 1;
  const pixels = randomBytes(row * side);
  for (let y = 0; y < side; y++) pixels[y * row] = 0;
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', header), chunk('IDAT', deflateSync(pixels, { level: 1 })), chunk('IEND', Buffer.alloc(0)),
  ]);
}

export const sha256 = (buffer) => createHash('sha256').update(buffer).digest('hex');

/** Records a measurement in the JSON report. */
export const measure = (name, value) =>
  test.info().annotations.push({ type: name, description: typeof value === 'string' ? value : JSON.stringify(value) });
