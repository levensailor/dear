import { expect, test } from '@playwright/test';

async function setRange(page: import('@playwright/test').Page, label: string, value: string) {
  await page.getByLabel(label, { exact: true }).fill(value);
}

async function canvasOpacity(page: import('@playwright/test').Page) {
  return page.locator('.shell').evaluate(node => Number(getComputedStyle(node, '::before').opacity));
}

async function backgroundAlpha(page: import('@playwright/test').Page, selector: string) {
  return page.locator(selector).evaluate(node => {
    const bg = getComputedStyle(node).backgroundColor;
    const slash = bg.match(/\/\s*([0-9.]+)\s*\)$/);
    if (slash) return Number(slash[1]);
    const match = bg.match(/rgba?\(([^)]+)\)/);
    if (!match) return 1;
    const parts = match[1].split(',').map(part => part.trim());
    return parts.length === 4 ? Number(parts[3]) : 1;
  });
}

test('Appearance opacity fades menus or the full app and stays solid under Reduce Transparency', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const shell = page.locator('.shell');
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await expect(page.getByLabel('Opacity', { exact: true })).toHaveValue('100');
  await expect(page.getByLabel('Opacity scope', { exact: true })).toHaveValue('full');

  const liquidSidebar = await backgroundAlpha(page, '.sidebar');
  const liquidMain = await backgroundAlpha(page, 'main');
  await setRange(page, 'Opacity', '40');
  await expect(page.locator('.opacity-value')).toHaveText('40%');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--menu-opacity').trim())).toBe('0.4');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--editor-opacity').trim())).toBe('0.4');
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(liquidSidebar - 0.2);
  expect(await backgroundAlpha(page, 'main')).toBeLessThan(liquidMain - 0.2);
  expect(await canvasOpacity(page)).toBeCloseTo(0.4, 2);
  await expect.poll(() => page.evaluate(() => getComputedStyle(document.body).backgroundColor)).toBe('rgba(0, 0, 0, 0)');

  await page.getByLabel('Opacity scope', { exact: true }).selectOption('menus');
  await expect(shell).toHaveAttribute('data-opacity-scope', 'menus');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--editor-opacity').trim())).toBe('1');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--menu-opacity').trim())).toBe('0.4');
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(1);
  expect(await backgroundAlpha(page, '.list')).toBeLessThan(1);
  expect(await backgroundAlpha(page, 'main')).toBeGreaterThan(0.8);
  expect(await canvasOpacity(page)).toBeCloseTo(0.4, 2);

  await page.getByLabel('Design System', { exact: true }).selectOption('blood');
  await expect(shell).toHaveAttribute('data-chrome', 'blood');
  await expect(shell).toHaveAttribute('data-translucent', 'true');
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(1);
  expect(await backgroundAlpha(page, '.list')).toBeLessThan(1);
  expect(await backgroundAlpha(page, '.topbar')).toBeLessThan(1);
  expect(await backgroundAlpha(page, '.blood-status')).toBeLessThan(1);
  expect(await backgroundAlpha(page, 'main')).toBe(1);

  await page.getByLabel('Opacity scope', { exact: true }).selectOption('full');
  await expect(shell).toHaveAttribute('data-opacity-scope', 'full');
  expect(await backgroundAlpha(page, 'main')).toBeLessThan(1);
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(1);

  await page.getByLabel('Design System', { exact: true }).selectOption('liquid');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(liquidSidebar - 0.2);
  expect(await backgroundAlpha(page, 'main')).toBeLessThan(liquidMain - 0.2);
  await page.getByLabel('Opacity scope', { exact: true }).selectOption('menus');

  await page.emulateMedia({ reducedMotion: 'reduce' });
  // Playwright's emulateMedia types omit reducedTransparency; Chromium honors it over CDP.
  const session = await page.context().newCDPSession(page);
  await session.send('Emulation.setEmulatedMedia', {
    features: [
      { name: 'prefers-reduced-motion', value: 'reduce' },
      { name: 'prefers-reduced-transparency', value: 'reduce' },
    ],
  });
  await expect(page.getByText('Reduce Transparency is on, so every section stays solid.')).toBeVisible();
  await expect(shell).toHaveAttribute('data-reduce-transparency', 'true');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--menu-opacity').trim())).toBe('1');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--editor-opacity').trim())).toBe('1');
  await expect.poll(() => backgroundAlpha(page, '.sidebar')).toBe(1);
  await expect.poll(() => backgroundAlpha(page, 'main')).toBe(1);
  await expect.poll(() => canvasOpacity(page)).toBeCloseTo(1, 2);
});
