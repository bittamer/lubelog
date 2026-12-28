import { existsSync } from 'node:fs';
import { defineConfig } from '@playwright/test';

// Set CHROMIUM_PATH, FIREFOX_PATH or WEBKIT_PATH to use a browser outside Playwright's cache.
const project = (name, variable) => {
  const executablePath = process.env[variable];
  if (executablePath && !existsSync(executablePath)) throw new Error(`${variable} does not exist`);
  return { name, metadata: { executablePath } };
};

export default defineConfig({
  testDir: 'e2e',
  outputDir: 'test-results',
  fullyParallel: true,
  workers: Number(process.env.WORKERS ?? 4),
  retries: 0,
  timeout: 80_000 /* Firefox restarts are slow on a busy machine. */,
  expect: { timeout: 10_000 },
  reporter: [['list'], ['json', { outputFile: 'test-results/results.json' }]],
  projects: [
    project('chromium', 'CHROMIUM_PATH'),
    project('firefox', 'FIREFOX_PATH'),
    project('webkit', 'WEBKIT_PATH'),
  ],
});
