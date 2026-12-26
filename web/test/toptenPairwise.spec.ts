import { expect, test, type Page } from '@playwright/test';
import { topTenBody } from '../src/topten.ts';

const comedies = topTenBody('Comedies', ['Airplane!', 'Groundhog Day']);
const concerts = topTenBody('Concerts');

async function mockCloud(page: Page) {
  const records = [
    { recordName: 'T1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Top 10/Comedies.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: comedies } } },
    { recordName: 'T2', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Top 10/Concerts.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: concerts } } },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Top 10'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') (window.saves ||= []).push(record);
          return { records: [{ ...record, recordChangeTag: 't' + Math.random() }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
}

type Save = { fields: { path: { value: string }; body: { value: string } } };
const lastBody = async (page: Page, path: string) => {
  const saves = await page.evaluate(() => ((window as unknown as { saves?: Save[] }).saves ?? []).map(save => ({ path: save.fields.path.value, body: save.fields.body.value })));
  return saves.filter(save => save.path === path).at(-1)?.body ?? '';
};

async function openTopTen(page: Page) {
  await mockCloud(page);
  await page.goto('/');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Top 10', exact: true }).click();
  const grid = page.locator('main .account-grid.toptens');
  await expect(grid.locator('.topten-tile')).toHaveCount(2);
  return grid;
}

test('dragging a slot reorders the list and this or that stays optional', async ({ page }) => {
  const grid = await openTopTen(page);
  const tile = grid.getByRole('region', { name: 'Top 10 Comedies' });
  await expect(tile.getByRole('button', { name: 'This or that for Top 10 Comedies' })).toBeVisible();
  await tile.locator('.topten-rank').nth(1).dragTo(tile.locator('.topten-rank').nth(0));
  await expect(tile.getByRole('textbox', { name: 'Top 10 Comedies number 1', exact: true })).toHaveValue('Groundhog Day');
  await expect.poll(() => lastBody(page, 'Top 10/Comedies.md')).toContain('1. Groundhog Day\n2. Airplane!');
});

test('this or that fills an empty list with arrow keys and escape leaves it', async ({ page }) => {
  const grid = await openTopTen(page);
  const tile = grid.getByRole('region', { name: 'Top 10 Concerts' });
  await tile.getByRole('button', { name: 'This or that for Top 10 Concerts' }).click();
  const dialog = page.getByRole('dialog', { name: 'This or that · Top 10 Concerts' });
  await expect(dialog).toBeVisible();
  await dialog.getByLabel('New item').fill('Radiohead');
  await dialog.getByRole('button', { name: 'Place it' }).click();
  await dialog.getByLabel('New item').fill('Björk');
  await dialog.getByRole('button', { name: 'Place it' }).click();
  await expect(dialog.getByRole('group', { name: /Which is better\? Left: Björk. Right: Radiohead/ })).toBeVisible();
  await page.keyboard.press('ArrowLeft');
  await expect(dialog.getByText('1. Björk')).toBeVisible();
  await expect.poll(() => lastBody(page, 'Top 10/Concerts.md')).toContain('1. Björk\n2. Radiohead');
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
  await expect(tile.getByRole('textbox', { name: 'Top 10 Concerts number 1', exact: true })).toHaveValue('Björk');
});

test('re-rank shows progress and can stop early from the keyboard flow', async ({ page }) => {
  const grid = await openTopTen(page);
  const tile = grid.getByRole('region', { name: 'Top 10 Comedies' });
  await tile.getByRole('button', { name: 'This or that for Top 10 Comedies' }).click();
  const dialog = page.getByRole('dialog', { name: 'This or that · Top 10 Comedies' });
  await dialog.getByRole('button', { name: 'Re-rank this list' }).click();
  await expect(dialog.getByText(/comparison 1 of up to 1/)).toBeVisible();
  await page.keyboard.press('ArrowRight');
  await expect(dialog.getByText('Saved this order on the list.')).toBeVisible();
  await expect.poll(() => lastBody(page, 'Top 10/Comedies.md')).toContain('1. Groundhog Day\n2. Airplane!');
});
