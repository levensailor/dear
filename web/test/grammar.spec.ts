import { expect, test } from '@playwright/test';

test('Harper underlines a grammar mistake in source mode and applies the fix on click', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/?sample=1');

  // Open the first note and switch to Markdown source mode.
  await page.locator('.note-row').first().click();
  await page.getByRole('button', { name: 'Show Markdown' }).click();

  const textarea = page.getByRole('textbox', { name: 'Markdown source' });
  await expect(textarea).toBeVisible();
  await textarea.fill('This is an test sentence.');

  // Harper loads lazily in a worker and underlines "an".
  const mark = page.locator('.grammar-mark').first();
  await expect(mark).toBeVisible({ timeout: 20_000 });
  await expect(mark).toHaveText('an');

  // Place caret inside the underlined word and click to open the fix popover.
  await textarea.evaluate((el: HTMLTextAreaElement) => {
    el.focus();
    el.setSelectionRange(9, 9);
  });
  await textarea.dispatchEvent('click');

  const popover = page.getByRole('dialog', { name: 'Grammar suggestions' });
  await expect(popover).toBeVisible();
  const fixButton = popover.getByRole('button', { name: 'a', exact: true });
  await expect(fixButton).toBeVisible();
  await fixButton.click();

  await expect(textarea).toHaveValue('This is a test sentence.');
  await expect(popover).toBeHidden();

  // Turning Grammar check off in Appearance clears underlines.
  await textarea.fill('This is an test sentence.');
  await expect(page.locator('.grammar-mark').first()).toBeVisible({ timeout: 10_000 });
  await page.locator('.appearance-trigger').click();
  await page.getByRole('checkbox', { name: 'Grammar check' }).uncheck();
  await expect(page.locator('.grammar-mark')).toHaveCount(0);
});
