import { expect, test } from '@playwright/test';

test('anyone can browse the marketplace, and adding needs a sign-in', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/marketplace');
  await expect(page.getByRole('heading', { name: 'Marketplace' })).toBeVisible();
  const tiles = page.getByRole('list', { name: 'Integrations' }).locator('.market-tile');
  await expect(tiles).toHaveCount(9);
  const kanban = page.getByRole('link', { name: 'Sign in to add Kanban' });
  await expect(kanban).toHaveAttribute('href', '/?add=kanban');
  await expect(tiles.filter({ hasText: 'Dev Folder' })).toContainText('Add it in the Mac app.');
  await expect(tiles.filter({ hasText: 'Skills' })).toContainText('Add it in the Mac or iPhone app.');
});

test('a signed-in visitor who picks an integration lands in its add dialog', async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem('dear.cksession.iCloud.com.levensailor.dear', 'fixture'));
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const database = {
      async fetchRecords(ids) { return { records: (Array.isArray(ids) ? ids : [ids]).map(id => ({ recordName: id, serverErrorCode: 'NOT_FOUND' })) }; },
      async saveRecords(record) { return { records: [{ ...record, recordChangeTag: 'saved' }] }; },
      async fetchRecordZoneChanges() { return { zones: [{ syncToken: 'done', records: [] }] }; },
    };
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: database,
      publicCloudDatabase: database,
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/marketplace');
  await page.getByRole('link', { name: 'Add Kanban' }).click();
  await expect(page.getByRole('dialog').getByRole('heading', { name: 'Kanban' })).toBeVisible();
  await expect(page.getByRole('textbox', { name: 'Board name' })).toBeVisible();
  expect(new URL(page.url()).searchParams.has('add')).toBe(false);
});
