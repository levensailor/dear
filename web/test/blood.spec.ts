import { expect, test } from '@playwright/test';

test('Look switches Blood on and Liquid Glass back without changing the glass shell', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const shell = page.locator('.shell');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');
  await expect(page.locator('.blood-status')).toHaveCount(0);
  const glassRadius = await page.locator('.sidebar').evaluate(node => getComputedStyle(node).borderRadius);

  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await page.getByLabel('Look', { exact: true }).selectOption('blood');
  await expect(shell).toHaveAttribute('data-chrome', 'blood');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-accent').trim().toLowerCase())).toBe('#c22546');
  await expect(page.locator('.blood-status')).toBeVisible();
  await expect(page.getByLabel('Theme', { exact: true })).toHaveCount(0);
  await expect(page.locator('.sidebar')).toHaveCSS('border-radius', '0px');

  await page.getByLabel('Look', { exact: true }).selectOption('liquid');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');
  await expect(page.locator('.blood-status')).toHaveCount(0);
  await expect(page.getByLabel('Theme', { exact: true })).toBeVisible();
  await expect(page.locator('.sidebar')).toHaveCSS('border-radius', glassRadius);
});
