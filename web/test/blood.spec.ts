import { expect, test } from '@playwright/test';

test('Look switches Blood on and Liquid Glass back without changing the glass shell', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/?sample=1');
  const shell = page.locator('.shell');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');
  await expect(page.locator('.blood-status')).toHaveCount(0);
  const glassRadius = await page.locator('.sidebar').evaluate(node => getComputedStyle(node).borderRadius);

  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await page.getByLabel('Design System', { exact: true }).selectOption('blood');
  await expect(shell).toHaveAttribute('data-chrome', 'blood');
  await expect(page.getByLabel('Theme', { exact: true })).toBeVisible();
  await page.getByLabel('Theme', { exact: true }).selectOption('nord');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-accent').trim().toLowerCase())).toBe('#88c0d0');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('System');
  await expect(page.locator('.blood-status')).toBeVisible();
  await expect(page.locator('.sidebar')).toHaveCSS('border-radius', '0px');
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();

  const sidebar = (await page.locator('.sidebar').boundingBox())!;
  const list = (await page.locator('.list').boundingBox())!;
  const sideSash = (await page.getByRole('separator', { name: 'Resize sidebar' }).boundingBox())!;
  const listSash = (await page.getByRole('separator', { name: 'Resize note list' }).boundingBox())!;
  expect(Math.abs(sideSash.x + sideSash.width / 2 - (sidebar.x + sidebar.width))).toBeLessThan(1.5);
  expect(Math.abs(listSash.x + listSash.width / 2 - (list.x + list.width))).toBeLessThan(1.5);

  await page.mouse.move(sideSash.x + sideSash.width / 2, sideSash.y + 80);
  await page.mouse.down();
  await page.mouse.move(sideSash.x + sideSash.width / 2 + 60, sideSash.y + 80);
  await page.mouse.up();
  const grown = (await page.locator('.sidebar').boundingBox())!;
  const movedSash = (await page.getByRole('separator', { name: 'Resize sidebar' }).boundingBox())!;
  expect(grown.width).toBeGreaterThan(sidebar.width + 40);
  expect(Math.abs(movedSash.x + movedSash.width / 2 - (grown.x + grown.width))).toBeLessThan(1.5);

  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await page.getByLabel('Design System', { exact: true }).selectOption('liquid');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');
  await expect(page.locator('.blood-status')).toHaveCount(0);
  await expect(page.getByLabel('Theme', { exact: true })).toBeVisible();
  await expect(page.locator('.sidebar')).toHaveCSS('border-radius', glassRadius);

  await page.getByLabel('Design System', { exact: true }).selectOption('te');
  await expect(shell).toHaveAttribute('data-chrome', 'te');
  await expect(page.getByLabel('Theme', { exact: true })).toHaveValue('nord');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-accent').trim().toLowerCase())).toBe('#88c0d0');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Helvetica Neue');
  await expect(page.locator('.blood-status')).toBeVisible();
  await page.getByLabel('Design System', { exact: true }).selectOption('liquid');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');

  await page.getByLabel('Theme', { exact: true }).selectOption('system');
  await page.getByLabel('Design System', { exact: true }).selectOption('te');
  await expect(shell).toHaveAttribute('data-chrome', 'te');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-background').trim().toLowerCase())).toBe('#f5f5f5');
  await expect(page.locator('.sidebar')).toHaveCSS('text-transform', 'lowercase');
});
