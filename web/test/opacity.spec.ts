import { expect, test } from '@playwright/test';

async function setRange(page: import('@playwright/test').Page, label: string, value: string) {
  await page.getByLabel(label, { exact: true }).evaluate((node, next) => {
    const input = node as HTMLInputElement;
    input.value = next;
    input.dispatchEvent(new Event('input', { bubbles: true }));
    input.dispatchEvent(new Event('change', { bubbles: true }));
  }, value);
}

async function backgroundAlpha(page: import('@playwright/test').Page, selector: string) {
  return page.locator(selector).evaluate(node => {
    const bg = getComputedStyle(node).backgroundColor;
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

  await setRange(page, 'Opacity', '40');
  await expect(page.locator('.opacity-value')).toHaveText('40%');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--menu-opacity').trim())).toBe('0.4');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--editor-opacity').trim())).toBe('0.4');
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(1);
  expect(await backgroundAlpha(page, 'main')).toBeLessThan(1);

  await page.getByLabel('Opacity scope', { exact: true }).selectOption('menus');
  await expect(shell).toHaveAttribute('data-opacity-scope', 'menus');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--editor-opacity').trim())).toBe('1');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--menu-opacity').trim())).toBe('0.4');
  expect(await backgroundAlpha(page, '.sidebar')).toBeLessThan(1);

  await page.emulateMedia({ reducedTransparency: 'reduce' });
  await expect(page.getByText('Reduce Transparency is on, so every section stays solid.')).toBeVisible();
  await expect(shell).toHaveAttribute('data-reduce-transparency', 'true');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--menu-opacity').trim())).toBe('1');
  await expect.poll(() => shell.evaluate(node => getComputedStyle(node).getPropertyValue('--editor-opacity').trim())).toBe('1');
  expect(await backgroundAlpha(page, '.sidebar')).toBe(1);
  expect(await backgroundAlpha(page, 'main')).toBe(1);
});
