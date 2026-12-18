// Captures the web app's sample library for the marketing site. Run by scripts/screenshots.sh from web/.
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'package.json'));
const { chromium } = require('@playwright/test');

const [base, out] = process.argv.slice(2);
const shots = [
  { name: 'web', viewport: { width: 1680, height: 1050 }, scale: 2 },
];

const browser = await chromium.launch();
for (const scheme of ['light', 'dark']) {
  for (const shot of shots) {
    const page = await browser.newPage({ viewport: shot.viewport, deviceScaleFactor: shot.scale, colorScheme: scheme, reducedMotion: 'reduce' });
    await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
    await page.goto(`${base}/?sample=1`);
    await page.locator('.note-row:visible, article:visible').first().waitFor();
    await page.waitForTimeout(800);
    await page.screenshot({ path: join(out, `${shot.name}-${scheme}.png`) });
    await page.close();
  }
}
await browser.close();
