import { expect, test } from '@playwright/test';
import { chromeStyles } from '../src/appearance.ts';

test('every profile keeps the same note and accent while changing component treatments', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/?sample=1');
  await page.getByRole('button', { name: /Field Notes/ }).first().click();
  const title = page.getByRole('textbox', { name: 'Note title' });
  await expect(title).toHaveValue('Field Notes');
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  const picker = page.getByLabel('Design System', { exact: true });
  const accent = page.getByLabel('Accent color', { exact: true });
  await accent.fill('#ffd21e');
  const shapes = new Set<string>();
  for (const style of chromeStyles) {
    await picker.selectOption(style);
    await expect(page.locator('.shell')).toHaveAttribute('data-chrome', style);
    await expect(accent).toHaveValue('#ffd21e');
    await expect(title).toHaveValue('Field Notes');
    shapes.add(await picker.evaluate(node => getComputedStyle(node).borderRadius));
  }
  expect(shapes.size).toBeGreaterThan(2);
});

test('Design System switches immediately, preserves typography and shares a resettable accent', async ({ page }) => {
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
  await expect(page.getByLabel('Theme', { exact: true })).toHaveCount(0);
  const accent = page.getByLabel('Accent color', { exact: true });
  await expect(accent).toHaveValue('#c22546');
  await accent.fill('#88c0d0');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-accent').trim().toLowerCase())).toBe('#88c0d0');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('System');
  await page.getByLabel('Font', { exact: true }).selectOption('Georgia');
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
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('System');
  await expect(page.locator('.sidebar')).toHaveCSS('border-radius', glassRadius);

  await page.getByLabel('Design System', { exact: true }).selectOption('te');
  await expect(shell).toHaveAttribute('data-chrome', 'te');
  await expect(accent).toHaveValue('#88c0d0');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-accent').trim().toLowerCase())).toBe('#88c0d0');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Helvetica Neue');
  await expect(page.locator('.blood-status')).toBeVisible();
  await page.getByLabel('Design System', { exact: true }).selectOption('liquid');
  await expect(shell).toHaveAttribute('data-chrome', 'liquid');

  await page.getByLabel('Design System', { exact: true }).selectOption('blood');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Georgia');
  await page.getByLabel('Design System', { exact: true }).selectOption('te');
  await page.getByRole('button', { name: 'Reset accent color' }).click();
  await expect(accent).toHaveValue('#f05a24');
  await expect(shell).toHaveAttribute('data-chrome', 'te');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-background').trim().toLowerCase())).toBe('#f5f5f5');
  await page.emulateMedia({ colorScheme: 'dark' });
  await expect(shell).toHaveAttribute('data-scheme', 'dark');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--dear-background').trim())).toBe('#000000');
  await page.reload();
  await expect(shell).toHaveAttribute('data-chrome', 'te');
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await page.getByLabel('Design System', { exact: true }).selectOption('blood');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Georgia');
  await expect(accent).toHaveValue('#ff718b');
  await page.getByRole('button', { name: 'Reset editor defaults' }).click();
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('System');
});

test('a selected sidebar category is a darker shade of the sidebar, not the accent', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/?sample=1');
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await page.getByLabel('Accent color', { exact: true }).fill('#e23b3b');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  const selected = nav.getByRole('button', { name: 'All notes', exact: true });
  const other = nav.getByRole('button', { name: 'Marketplace', exact: true });
  await expect(selected).toHaveAttribute('aria-pressed', 'true');
  await expect.poll(() => selected.locator('.library-icon').evaluate(node => getComputedStyle(node).color)).toBe('rgb(226, 59, 59)');
  const selectedWash = await selected.evaluate(node => getComputedStyle(node).backgroundColor);
  await other.hover();
  const hoverWash = await other.evaluate(node => getComputedStyle(node).backgroundColor);
  const channels = (value: string) => (value.match(/[\d.]+/g) ?? []).map(Number);
  const selectedChannels = channels(selectedWash);
  const hoverChannels = channels(hoverWash);
  const alpha = (parts: number[]) => parts.length > 3 ? parts[3]! : 1;
  if (alpha(selectedChannels) < 1 && alpha(hoverChannels) < 1) {
    expect(alpha(selectedChannels)).toBeGreaterThan(alpha(hoverChannels));
  } else {
    const luma = (parts: number[]) => parts[0]! + parts[1]! + parts[2]!;
    expect(luma(selectedChannels)).toBeLessThan(luma(hoverChannels));
  }
  expect(Math.abs(selectedChannels[0]! - selectedChannels[2]!)).toBeLessThan(12);
});
