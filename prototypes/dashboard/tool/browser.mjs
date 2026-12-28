// Finds Playwright without adding a package to the prototype.
// PLAYWRIGHT=<dir containing node_modules/playwright>, CHROMIUM=<binary>, ENGINE=chromium|webkit|firefox
import { createRequire } from 'node:module';
import { homedir } from 'node:os';

const root = process.env.PLAYWRIGHT ?? `${homedir()}/.local/share/mise/installs/playwright/latest`;
export const playwright = createRequire(`${root}/node_modules/playwright/`)('playwright');
export const engine = process.env.ENGINE ?? 'chromium';
export const launch = (options = {}) => playwright[engine].launch({
  ...(engine === 'chromium' ? { executablePath: process.env.CHROMIUM ?? '/usr/bin/chromium' } : {}), ...options });

export async function ready(page) {
  await page.waitForFunction(() => !document.getElementById('boot'), null, { timeout: 60000 });
  await page.waitForTimeout(350);
}

export const median = values => [...values].sort((a, b) => a - b)[Math.floor(values.length / 2)];
