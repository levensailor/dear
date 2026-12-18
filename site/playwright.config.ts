import { defineConfig } from '@playwright/test';

const port = 4322;

export default defineConfig({
  testDir: './test',
  testMatch: '*.spec.ts',
  use: { baseURL: `http://127.0.0.1:${port}`, channel: process.env.PLAYWRIGHT_CHANNEL },
  webServer: {
    command: `npx astro preview --host 127.0.0.1 --port ${port}`,
    url: `http://127.0.0.1:${port}`,
    reuseExistingServer: !process.env.CI,
  },
});
