import { expect, test } from '@playwright/test';

test('the sidebar and note list resize by dragging their edges', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/?sample=1');
  await expect(page.locator('.sidebar').getByRole('link', { name: 'Marketplace' })).toHaveAttribute('href', 'https://marketplace.dearnotes.app');
  const sidebar = page.locator('.sidebar');
  const list = page.locator('.list');
  const beforeSide = (await sidebar.boundingBox())!.width;
  const beforeList = (await list.boundingBox())!.width;
  const sideSash = page.getByRole('separator', { name: 'Resize sidebar' });
  const sideBox = (await sideSash.boundingBox())!;
  await page.mouse.move(sideBox.x + sideBox.width / 2, sideBox.y + 80);
  await page.mouse.down();
  await page.mouse.move(sideBox.x + sideBox.width / 2 + 90, sideBox.y + 80);
  await page.mouse.up();
  expect((await sidebar.boundingBox())!.width).toBeGreaterThan(beforeSide + 70);
  const listSash = page.getByRole('separator', { name: 'Resize note list' });
  const listBox = (await listSash.boundingBox())!;
  await page.mouse.move(listBox.x + listBox.width / 2, listBox.y + 80);
  await page.mouse.down();
  await page.mouse.move(listBox.x + listBox.width / 2 - 80, listBox.y + 80);
  await page.mouse.up();
  expect((await list.boundingBox())!.width).toBeLessThan(beforeList - 60);
  await page.reload();
  expect((await sidebar.boundingBox())!.width).toBeGreaterThan(beforeSide + 70);
});

test('an empty library can add an integration and open the device guide', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto('/?sample=1');
  const rows = page.locator('.note-row');
  await expect(rows).toHaveCount(6);
  await rows.first().click();
  await rows.last().click({ modifiers: ['Shift'] });
  await page.locator('.list-actions').getByRole('button', { name: 'Trash 6 notes' }).click();
  await expect(page.getByRole('heading', { name: 'Open a note.' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Create a note' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Add Integration' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'View Docs' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Songs', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Lyrics', exact: true })).toHaveCount(0);

  await page.getByRole('button', { name: 'Add Integration' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByRole('heading', { name: 'Add Integration' })).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Lyrics' })).toHaveCount(0);
  await dialog.getByRole('button', { name: 'Songs' }).click();
  await expect(dialog.getByText(/lyrics editor with an iPhone on the page/)).toBeVisible();
  await dialog.getByRole('button', { name: 'Close' }).click();
  await expect(dialog).toHaveCount(0);

  await page.getByRole('button', { name: 'View Docs' }).click();
  await expect(page.getByRole('tab', { name: 'Web', selected: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Authentication' })).toBeVisible();
  await expect(page.getByText('Sign in with Apple.')).toBeVisible();
  await page.getByRole('tab', { name: 'macOS' }).click();
  await expect(page.getByText('Visual Studio Code')).toBeVisible();
  await expect(page.getByText('Sign in with Apple.')).toHaveCount(0);
  await page.getByRole('tab', { name: 'iOS' }).click();
  await expect(page.getByText('Face ID')).toBeVisible();
  await page.getByRole('button', { name: 'Show Markdown' }).click();
  const source = page.getByRole('textbox', { name: 'Markdown source' });
  await expect(source).toHaveValue(/<!-- device: macos -->/);
  await expect(source).toHaveValue(/<!-- device: ios -->/);
  await expect(source).toHaveValue(/<!-- device: web -->/);
});
