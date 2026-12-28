import { expect, measure, noisePng, saved, sha256, test } from './harness.mjs';

const receipt = noisePng(120);

const sync = async (device, message) => {
  await device.press('Sync now');
  await expect(device.page.getByText(message)).toBeAttached();
};

test('reading and receipt survive offline reload and restart, then replay once', async ({ device }) => {
  const { page } = device;
  await device.open('autosync=0');
  await device.waitUntilOfflineReady();
  await device.stopServer(); // Nothing is listening from here on.

  await page.reload();
  await device.ready();
  await device.type('Odometer (km)', '45210');
  await device.type('Note', 'Shell receipt');
  await device.attachReceipt(receipt);
  await device.save();
  await expect(saved(page)).toBeAttached();
  await expect(page.getByText('Pending: 1')).toBeAttached();
  const before = await device.state();
  expect(before.entries).toHaveLength(1);
  expect(Object.values(before.files)).toEqual([sha256(receipt)]);
  expect(before.attachments[0]).toMatchObject({ sha256: sha256(receipt), byte_length: receipt.length });
  measure('backend', before.backend);

  await page.reload();
  await device.ready();
  expect(await device.state()).toEqual(before);

  await device.restartBrowser();
  await device.open('autosync=0');
  expect(await device.state()).toEqual(before);
  await expect(device.page.getByRole('img', { name: 'Receipt for 45210 km' })).toBeAttached();
  await device.screenshot('offline-after-restart');
  await sync(device, 'Sync failed. Entries are kept on this device.');
  expect((await device.state()).entries[0]).toMatchObject({ state: 'pending', attempts: 1 });

  // Both commits succeed on the server, and both answers are lost.
  await device.startServer();
  Object.assign(device.server.loseResponse, { files: 1, records: 1 });
  await sync(device, 'Sync failed. Entries are kept on this device.');
  await expect.poll(() => device.server.state().requests.length).toBe(1);
  await expect.poll(async () => (await device.state()).entries[0].attempts).toBe(2);
  await sync(device, 'Sync failed. Entries are kept on this device.');
  await expect.poll(() => device.server.state().requests.length).toBe(3);
  await expect.poll(async () => (await device.state()).entries[0].attempts).toBe(3);
  await sync(device, 'Synchronized.');

  const [entry] = before.entries;
  const [file] = before.attachments;
  const server = device.server.state();
  expect(server.requests).toEqual([
    { kind: 'files', id: file.id, outcome: 'created', response: 'lost' },
    { kind: 'files', id: file.id, outcome: 'repeated', response: 'sent' },
    { kind: 'records', id: entry.id, outcome: 'created', response: 'lost' },
    { kind: 'records', id: entry.id, outcome: 'repeated', response: 'sent' },
  ]);
  expect(server.records).toEqual([{ id: entry.id, odometer_km: 45210 }]);
  expect(server.files).toEqual([{ id: file.id, sha256: sha256(receipt), bytes: receipt.length }]);
  expect(server.filesOnDisk).toEqual([file.id]);
  await expect(device.page.getByText('Pending: 0')).toBeAttached();
  expect(device.externalRequests).toEqual([]);
});

test('entries confirmed just before the browser is killed are still there', async ({ device }) => {
  await device.open('autosync=0');
  await device.waitUntilOfflineReady();
  for (const km of ['100', '200', '300']) {
    await device.type('Odometer (km)', km);
    await device.attachReceipt(receipt);
    await device.press('Save reading');
    await expect(saved(device.page)).toBeAttached(); // The page is new, so this is not an older message.
    await device.restartBrowser({ kill: true });
    await device.open('autosync=0');
  }
  const state = await device.state();
  expect(state.integrity).toEqual({ integrity_check: 'ok' });
  expect(state.entries.map((e) => e.odometer_km)).toEqual([100, 200, 300]);
  expect(Object.keys(state.files).sort()).toEqual(state.attachments.map((a) => a.id).sort());
});

test('browser killed between a lost response and the retry does not duplicate the entry', async ({ device }) => {
  await device.open('autosync=0');
  for (const km of ['100', '200']) {
    await device.type('Odometer (km)', km);
    await device.attachReceipt(receipt);
    await device.save();
    await expect(saved(device.page)).toBeAttached();
  }
  // Lose the first record response, then kill the browser before any retry.
  device.server.loseResponse.records = 1;
  await sync(device, 'Sync failed. Entries are kept on this device.');
  await device.restartBrowser({ kill: true });
  await device.open(); // Automatic sync at launch.
  await expect.poll(() => device.server.state().records.map((r) => r.odometer_km)).toEqual([100, 200]);
  await expect(device.page.getByText('Pending: 0')).toBeAttached();
  const server = device.server.state();
  expect(server.records).toHaveLength(2);
  expect(server.filesOnDisk).toHaveLength(2);
  expect(server.requests.filter((r) => r.outcome === 'repeated')).toHaveLength(1);
});

test('two tabs save and sync at the same time without loss or duplicates', async ({ device }) => {
  await device.open('autosync=0');
  const second = await device.context.newPage();
  await device.open('autosync=0', second);
  const tabs = [device.page, second];
  for (const [i, tab] of tabs.entries()) {
    await tab.bringToFront();
    await device.type('Odometer (km)', String(1000 + i), tab);
    await device.attachReceipt(receipt, tab);
  }
  await Promise.all(tabs.map((tab) => tab.getByRole('button', { name: 'Save reading' }).dispatchEvent('click')));
  for (const tab of tabs) {
    await tab.bringToFront();
    await expect(saved(tab)).toBeAttached();
  }
  await Promise.all(tabs.map((tab) => tab.getByRole('button', { name: 'Sync now' }).dispatchEvent('click')));
  for (const tab of tabs) {
    await tab.bringToFront();
    await expect(tab.getByText('Synchronized.')).toBeAttached();
  }
  const server = device.server.state();
  expect(server.records.map((r) => r.odometer_km).sort()).toEqual([1000, 1001]);
  expect(server.requests.every((r) => r.outcome === 'created')).toBe(true);
  expect(server.filesOnDisk).toHaveLength(2);
});

test('file left behind by a crash before the row commit is removed at the next start', async ({ device }) => {
  await device.open('autosync=0');
  await device.page.evaluate(async () => {
    const root = await navigator.storage.getDirectory();
    const directory = await root.getDirectoryHandle('attachments', { create: true });
    const writable = await (await directory.getFileHandle('orphan', { create: true })).createWritable();
    await writable.write('partial');
    await writable.close();
  });
  expect(Object.keys((await device.state()).files)).toEqual(['orphan']);
  await device.page.reload();
  await device.ready();
  expect((await device.state()).files).toEqual({});
});

test('request the browser resends by itself is recognized by the server', async ({ device }) => {
  await device.stopServer();
  await device.startServer({ keepAlive: true });
  await device.open('autosync=0');
  await device.type('Odometer (km)', '500');
  await device.attachReceipt(receipt);
  await device.save();
  await expect(saved(device.page)).toBeAttached();
  device.server.loseResponse.records = 1; // The upload just before leaves a reusable connection.
  await device.press('Sync now');
  await expect.poll(async () => {
    const [entry] = (await device.state()).entries;
    return entry.state === 'accepted' || entry.attempts > 0;
  }).toBe(true);
  const [entry] = (await device.state()).entries;
  const records = device.server.state().requests.filter((r) => r.kind === 'records');
  measure('after one lost response', { app: entry.state, appFailures: entry.attempts, requests: records.map((r) => r.outcome) });
  if (entry.state === 'pending') await sync(device, 'Synchronized.');
  await expect(device.page.getByText('Pending: 0')).toBeAttached();
  expect(device.server.state().records).toHaveLength(1);
});

test('opening the IndexedDB experiment preserves pending OPFS receipts', async ({ device }) => {
  await device.open('autosync=0');
  await device.type('Odometer (km)', '45210');
  await device.attachReceipt(receipt);
  await device.save();
  await expect(saved(device.page)).toBeAttached();
  const before = await device.state();
  expect(Object.values(before.files)).toEqual([sha256(receipt)]);

  await device.restartBrowser();
  await device.open('autosync=0&storage=indexeddb');
  expect((await device.state()).total).toBe(0);
  await device.restartBrowser();
  await device.open('autosync=0');
  expect(await device.state()).toEqual(before);
});
