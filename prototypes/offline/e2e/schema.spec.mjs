import { expect, measure, test } from './harness.mjs';

const seed = async (device, count) => {
  await device.page.goto(`${device.origin}/?seedV1=${count}`);
  await expect(device.page.getByText('Version 1 database seeded')).toBeAttached({ timeout: 25_000 });
};
const columns = ['id', 'vehicle', 'recorded_at', 'odometer_km', 'note', 'state', 'attempts', 'last_error'];
const queries = (device) => device.page.evaluate(async () => JSON.parse(await globalThis.prototypeQueries()));
const results = (all) => Object.fromEntries(Object.entries(all).map(([k, v]) => [k, [v.rows, v.first, v.last]]));

test('version 1 storage migrates with its unsent entry, and queries agree after restart', async ({ device }) => {
  await seed(device, 9000);
  await device.restartBrowser();
  await device.open('autosync=0');
  const state = await device.state();
  expect(state).toMatchObject({
    userVersion: { user_version: 2 }, integrity: { integrity_check: 'ok' }, columns, total: 9001,
  });
  expect(state.entries).toEqual([expect.objectContaining({
    id: 'v1-pending', odometer_km: 99999, note: 'unsent before upgrade', state: 'pending', attempts: 0, last_error: null,
  })]);

  const first = await queries(device);
  // Avanza holds every third seeded row, i = 0, 3, ..., 8997, plus the unsent one.
  expect(first.latest).toMatchObject({ rows: 50, first: { id: 'v1-pending' }, last: { id: 'seed-008853' } });
  expect(first.search).toMatchObject({ rows: 30, first: { id: 'seed-008700' }, last: { id: 'seed-000000' } });
  expect(first.monthly.first).toEqual({ month: '2020-01', km: 183 * 7, n: 62 });
  expect(first.latest.plan.join()).toContain('entries_history');
  measure('queries', Object.fromEntries(Object.entries(first).map(([k, v]) => [k, { medianMs: v.medianMs, maxMs: v.maxMs }])));

  await device.type('Search notes', 'oil change 8700');
  await expect(device.page.getByText('oil change 8700')).toBeAttached();

  await device.restartBrowser();
  await device.open('autosync=0');
  expect(results(await queries(device))).toEqual(results(first));

  await device.press('Sync now');
  await expect(device.page.getByText('Pending: 0')).toBeAttached();
  expect(device.server.state().records).toEqual([{ id: 'v1-pending', odometer_km: 99999 }]);
});

test('interrupted migration rolls back and completes at the next start', async ({ device }) => {
  await seed(device, 300);
  await device.page.goto(`${device.origin}/?interruptMigration=1`);
  await expect(device.page.getByText('Saving is unavailable in this browser.')).toBeAttached({ timeout: 20_000 });
  await device.open('autosync=0');
  expect(await device.state()).toMatchObject({
    userVersion: { user_version: 2 }, integrity: { integrity_check: 'ok' }, columns, total: 301,
    entries: [{ id: 'v1-pending', state: 'pending' }],
  });
});
