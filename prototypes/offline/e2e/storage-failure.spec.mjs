import { expect, measure, noisePng, notSaved, saved, sha256, test } from './harness.mjs';

const usage = (device) => device.page.evaluate(async () => (await navigator.storage.estimate()).usage);

/** Leaves about `spare` bytes for the origin. Returns how the limit was applied. */
async function limitStorage(device, spare, query) {
  if (device.engine === 'chromium') {
    const quotaSize = (await usage(device)) + spare;
    const session = await device.context.newCDPSession(device.page);
    await session.send('Storage.overrideQuotaForOrigin', { origin: device.origin, quotaSize });
    return { method: 'browser quota (CDP)', restore: () => session.send('Storage.overrideQuotaForOrigin', { origin: device.origin }) };
  }
  if (device.engine === 'firefox') {
    // The per-site limit is a fifth of this total, in KiB, and at least 10 MiB.
    const fixedLimit = Math.ceil(((await usage(device)) + spare) * 5 / 1024);
    await device.restartBrowser({ preferences: { 'dom.quotaManager.temporaryStorage.fixedLimit': fixedLimit } });
    await device.open(query);
    return {
      method: 'browser quota (preference)',
      restore: async () => { await device.restartBrowser({ preferences: { 'dom.quotaManager.temporaryStorage.fixedLimit': -1 } }); await device.open(query); },
      restarts: true,
    };
  }
  // Playwright's WebKit has no quota control, so this one raises the error itself.
  await device.page.evaluate(() => {
    const prototype = FileSystemWritableFileStream.prototype;
    globalThis.originalWrite = prototype.write;
    prototype.write = async () => { throw new DOMException('Injected by the test', 'QuotaExceededError'); };
  });
  return {
    method: 'injected exception',
    restore: () => device.page.evaluate(() => { FileSystemWritableFileStream.prototype.write = globalThis.originalWrite; }),
  };
}

test('full storage while writing the receipt shows no save confirmation and keeps the form', async ({ device }) => {
  const large = noisePng(1000); // About 3 MB.
  const query = 'autosync=0';
  await device.open(query);
  await device.waitUntilOfflineReady();
  const limit = await limitStorage(device, 1_000_000, query);
  measure('quota', limit.method);
  measure('estimate', await device.page.evaluate(async () => { const { quota, usage } = await navigator.storage.estimate(); return { quota, usage }; }));

  await device.type('Odometer (km)', '777');
  await device.attachReceipt(large);
  await device.save();
  await expect(notSaved(device.page)).toBeAttached();
  await expect(saved(device.page)).toHaveCount(0);
  measure('message', await notSaved(device.page).textContent());
  await expect(device.page.getByText('Pending: 0')).toBeAttached();
  expect(await device.state()).toMatchObject({ total: 0, attachments: [], files: {}, integrity: { integrity_check: 'ok' } });
  await expect(device.page.getByText(`Receipt attached: ${large.length} bytes`)).toBeAttached();
  await device.screenshot('storage-full');

  await limit.restore();
  if (limit.restarts) {
    await device.type('Odometer (km)', '777');
    await device.attachReceipt(large);
  }
  await device.save();
  await expect(saved(device.page)).toBeAttached();
  await device.page.reload();
  await device.ready();
  const state = await device.state();
  expect(state.entries.map((e) => e.odometer_km)).toEqual([777]);
  expect(Object.values(state.files)).toEqual([sha256(large)]);
});

test('full storage while SQLite commits rolls back the entry and its receipt', async ({ device }) => {
  test.skip(device.engine === 'webkit', 'No way to limit storage inside the WebKit worker');
  const query = 'autosync=0';
  await device.open(query);
  await device.waitUntilOfflineReady();
  const limit = await limitStorage(device, 50_000, query);
  measure('quota', limit.method);
  measure('estimate', await device.page.evaluate(async () => { const { quota, usage } = await navigator.storage.estimate(); return { quota, usage }; }));

  // The receipt fits. The note does not, so SQLite itself runs out of space.
  await device.type('Odometer (km)', '888');
  await device.type('Note', 'n'.repeat(100_000));
  await device.attachReceipt(noisePng(60));
  await device.save();
  await expect(notSaved(device.page)).toBeAttached();
  await expect(saved(device.page)).toHaveCount(0);
  measure('message', (await notSaved(device.page).textContent()).slice(0, 200));
  expect(await device.state()).toMatchObject({ total: 0, attachments: [], files: {}, integrity: { integrity_check: 'ok' } });

  await limit.restore();
  await device.open(query);
  await device.type('Odometer (km)', '889');
  await device.save();
  await expect(saved(device.page)).toBeAttached();
  await device.page.reload();
  await device.ready();
  const state = await device.state();
  expect(state.entries.map((e) => e.odometer_km)).toEqual([889]);
  expect(state.integrity).toEqual({ integrity_check: 'ok' });
});

test('start with no space left is refused, and history returns once space is freed', async ({ device }) => {
  test.skip(device.engine !== 'chromium', 'Needs a quota that changes while the page is open');
  await device.open('autosync=0');
  await device.waitUntilOfflineReady();
  await device.type('Odometer (km)', '100');
  await device.save();
  await expect(saved(device.page)).toBeAttached();
  const limit = await limitStorage(device, 0);

  const refusal = device.page.getByText('Saving is unavailable in this browser.');
  await device.page.goto(`${device.origin}/?autosync=0`);
  await expect(refusal).toBeAttached({ timeout: 20_000 });
  measure('message', await refusal.textContent());

  await limit.restore();
  await device.open('autosync=0');
  expect((await device.state()).entries.map((e) => e.odometer_km)).toEqual([100]);
});

// Chromium does not apply its overridden quota to IndexedDB, so the flush is made
// to fail inside the worker by aborting the transaction, as a full disk would.
const failingFlush = `{
  let failing = false;
  new BroadcastChannel('fault').onmessage = (event) => { failing = event.data; };
  const commit = IDBTransaction.prototype.commit;
  IDBTransaction.prototype.commit = function () {
    return failing && this.mode === 'readwrite' ? this.abort() : commit.call(this);
  };
}
`;

const setFault = async (device, value) => {
  await device.page.evaluate((v) => { (globalThis.fault ??= new BroadcastChannel('fault')).postMessage(v); }, value);
  await device.page.waitForTimeout(300);
};

test('save recovers without a page reload after reopening the database failed too', async ({ device }) => {
  const query = 'autosync=0&storage=indexeddb';
  await device.stopServer();
  await device.startServer({ workerPrefix: failingFlush });
  await device.restartBrowser({ serviceWorkers: 'block' }); // Its cache would hide the missing file.
  await device.open(query);
  await device.type('Odometer (km)', '100');
  await setFault(device, true);
  device.server.unreachable.add('sqlite3.wasm');
  await device.save();
  await expect(notSaved(device.page)).toBeAttached();
  await expect(device.page.getByText('Saved entries are not readable yet.')).toBeAttached();

  await setFault(device, false);
  device.server.unreachable.clear();
  await device.save(); // Same form, same entry ID.
  await expect(saved(device.page)).toBeAttached();
  await device.restartBrowser();
  await device.open(query);
  expect((await device.state()).entries.map((e) => e.odometer_km)).toEqual([100]);
});

// IndexedDB is refused by default. These two show why, and what makes it survivable.
for (const reopen of [true, false]) {
  test(`IndexedDB after a failed flush, ${reopen ? 'reopening' : 'without reopening'} the database`, async ({ device }) => {
    const query = `autosync=0&storage=indexeddb${reopen ? '' : '&reopen=0'}`;
    await device.stopServer();
    await device.startServer({ workerPrefix: failingFlush });
    await device.open(query);
    await device.type('Odometer (km)', '100');
    await device.save();
    await expect(saved(device.page)).toBeAttached();

    await setFault(device, true);
    await device.type('Odometer (km)', '200');
    await device.type('Note', 'n'.repeat(20_000)); // Several new pages.
    await device.save();
    await expect(notSaved(device.page)).toBeAttached();
    const afterFailure = (await device.state()).entries.map((e) => e.odometer_km);

    await setFault(device, false);
    await device.type('Note', '');
    await device.type('Odometer (km)', '300');
    await device.save();
    await expect(saved(device.page).or(notSaved(device.page))).toBeAttached();
    const thirdSave = (await saved(device.page).count()) ? 'confirmed' : 'refused';

    await device.restartBrowser();
    await device.page.goto(`${device.origin}/?${query}`);
    const outcome = await device.page.waitForFunction(() => globalThis.prototypeState !== undefined, null, { timeout: 8000 })
      .then(() => device.state())
      .then((state) => ({ rows: state.entries.map((e) => e.odometer_km), integrity: state.integrity.integrity_check }))
      .catch(async () => ({ failure: (await device.page.locator('flt-semantics').allTextContents()).join(' ').slice(0, 200) }));
    measure('observed', { rowsShownAfterFailure: afterFailure, thirdSave, afterRestart: outcome });
    if (reopen) {
      expect(afterFailure).toEqual([100]);
      expect(thirdSave).toBe('confirmed');
      expect(outcome).toEqual({ rows: [100, 300], integrity: 'ok' });
    } else {
      // The worker's memory keeps an entry that storage never received.
      expect(afterFailure).toEqual([100, 200]);
      expect(outcome).not.toEqual({ rows: [100, 200, 300], integrity: 'ok' });
    }
  });
}

test('without cross-origin isolation headers', async ({ device }) => {
  await device.stopServer();
  await device.startServer({ isolated: false });
  await device.page.goto(`${device.origin}/?autosync=0`);
  const refused = device.page.getByText('Saving is unavailable in this browser.');
  const usable = device.page.getByRole('button', { name: 'Save reading' });
  await expect(refused.or(usable)).toBeAttached({ timeout: 20_000 });
  measure('result', (await refused.count()) ? await refused.textContent() : (await device.state()).backend);
  if (device.engine === 'chromium') await expect(refused).toBeAttached();
});

test('losing the isolation headers later must not show an empty history', async ({ device }) => {
  await device.open('autosync=0');
  await device.waitUntilOfflineReady();
  await device.type('Odometer (km)', '100');
  await device.save();
  await expect(saved(device.page)).toBeAttached();

  // A proxy change drops the headers, and a new shell replaces the cached one.
  await device.stopServer();
  await device.startServer({ isolated: false });
  await device.page.goto(`${device.origin}/version.json`);
  await device.page.evaluate(async () => {
    for (const registration of await navigator.serviceWorker.getRegistrations()) await registration.unregister();
    for (const key of await caches.keys()) await caches.delete(key);
  });

  await device.open('autosync=0&storage=drift-default');
  const drift = await device.state();
  measure('WasmDatabase.open', { backend: drift.backend, rows: drift.total });

  await device.page.goto(`${device.origin}/?autosync=0`);
  const refused = device.page.getByText('Saving is unavailable in this browser.');
  await expect(refused.or(device.page.getByText(/^Pending: 1/))).toBeAttached({ timeout: 20_000 });
  measure('prototype', (await refused.count()) ? 'refused to open' : (await device.state()).backend);
  if (device.engine === 'chromium') {
    expect(drift).toMatchObject({ backend: 'sharedIndexedDb', total: 0 });
    await expect(refused).toBeAttached();
  }
});
