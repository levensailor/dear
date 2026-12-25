import { expect, test, type Page } from '@playwright/test';
import { topTenBody, topTenTopics } from '../src/topten.ts';

const comedies = topTenBody('Comedies', ['Airplane!', '', 'Groundhog Day']);
const concerts = topTenBody('Concerts');

async function mockCloud(page: Page, lists: boolean) {
  const records = [
    ...(lists ? [
      { recordName: 'T1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Top 10/Comedies.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: comedies } } },
      { recordName: 'T2', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Top 10/Concerts.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: concerts } } },
    ] : []),
    { recordName: 'G', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Inbox/Grocery.md' }, modified: { value: 50 }, pinned: { value: 0 }, body: { value: '# Grocery list\n' } } },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ${lists ? "['Top 10']" : '[]'} }) } } };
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
const saves = (page: Page) => page.evaluate(() => ((window as unknown as { saves?: Save[] }).saves ?? []).map(save => ({ path: save.fields.path.value, body: save.fields.body.value })));
const lastBody = async (page: Page, path: string) => (await saves(page)).filter(save => save.path === path).at(-1)?.body ?? '';

async function openTopTen(page: Page) {
  await mockCloud(page, true);
  await page.goto('/');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Top 10', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const grid = page.locator('main .account-grid.toptens');
  await expect(grid.locator('.topten-tile')).toHaveCount(2);
  return { nav, grid };
}

test('each Top 10 tile shows its title and slots 1 to 10, and stays out of All Notes', async ({ page }) => {
  const { nav, grid } = await openTopTen(page);
  const tile = grid.getByRole('region', { name: 'Top 10 Comedies' });
  await expect(tile.getByRole('heading', { name: 'Top 10 Comedies' })).toBeVisible();
  await expect(tile.locator('.topten-rank')).toHaveText(['1', '2', '3', '4', '5', '6', '7', '8', '9', '10']);
  await expect(tile.getByRole('textbox', { name: 'Top 10 Comedies number 1', exact: true })).toHaveValue('Airplane!');
  await expect(tile.getByRole('textbox', { name: 'Top 10 Comedies number 3' })).toHaveValue('Groundhog Day');
  await expect(grid.getByRole('button', { name: 'New Top 10 list' })).toBeVisible();

  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row')).toContainText('Grocery list');
  await expect(page.locator('.note-row', { hasText: 'Comedies' })).toHaveCount(0);
});

test('clicking a slot edits it in place and saves without opening the list', async ({ page }) => {
  const { grid } = await openTopTen(page);
  const tile = grid.getByRole('region', { name: 'Top 10 Comedies' });
  const second = tile.getByRole('textbox', { name: 'Top 10 Comedies number 2' });
  await second.click();
  await second.fill('Superbad');
  await page.keyboard.press('Enter');
  await expect(tile.getByRole('textbox', { name: 'Top 10 Comedies number 3' })).toBeFocused();
  await expect.poll(() => lastBody(page, 'Top 10/Comedies.md')).toContain('1. Airplane!\n2. Superbad\n3. Groundhog Day\n');
  await expect(page.locator('.list')).toBeHidden();
  await expect(page.getByRole('dialog')).toHaveCount(0);

  const tenth = tile.getByRole('textbox', { name: 'Top 10 Comedies number 10' });
  await tenth.fill('Step Brothers');
  await tenth.blur();
  await expect.poll(() => lastBody(page, 'Top 10/Comedies.md')).toContain('2. Superbad\n3. Groundhog Day\n4.\n5.\n6.\n7.\n8.\n9.\n10. Step Brothers\n');

  const first = tile.getByRole('textbox', { name: 'Top 10 Comedies number 1', exact: true });
  await first.fill('Changed my mind');
  await page.keyboard.press('Escape');
  await expect(first).toHaveValue('Airplane!');
});

test('a plus tile creates a list for any topic', async ({ page }) => {
  const { grid } = await openTopTen(page);
  await grid.getByRole('button', { name: 'New Top 10 list' }).click();
  const dialog = page.getByRole('dialog', { name: 'New Top 10 list' });
  await dialog.getByLabel('Topic').fill('Concerts');
  await dialog.getByRole('button', { name: 'Create list' }).click();
  await expect(dialog.getByRole('alert')).toHaveText('There is already a list for that topic.');
  await dialog.getByLabel('Topic').fill('Road Trips');
  await dialog.getByRole('button', { name: 'Create list' }).click();
  await expect(grid.getByRole('region', { name: 'Top 10 Road Trips' })).toBeVisible();
  expect(await lastBody(page, 'Top 10/Road Trips.md')).toBe(topTenBody('Road Trips'));
});

test('adding Top 10 seeds the nine empty lists once', async ({ page }) => {
  await mockCloud(page, false);
  await page.goto('/?add=topten');
  await page.getByRole('button', { name: 'Create Top 10' }).click();
  const grid = page.locator('main .account-grid.toptens');
  await expect(grid.locator('.topten-tile')).toHaveCount(topTenTopics.length);
  for (const topic of topTenTopics) {
    await expect(grid.getByRole('region', { name: `Top 10 ${topic}` }).locator('input')).toHaveCount(10);
  }
  const created = (await saves(page)).filter(save => save.path.startsWith('Top 10/'));
  expect(created.map(save => save.path).sort()).toEqual(topTenTopics.map(topic => `Top 10/${topic}.md`).sort());
});

test('adding Top 10 again fills in only the missing lists and keeps the ones already there', async ({ page }) => {
  await mockCloud(page, true);
  await page.goto('/?add=topten');
  await page.getByRole('button', { name: 'Add missing lists' }).click();
  const grid = page.locator('main .account-grid.toptens');
  await expect(grid.locator('.topten-tile')).toHaveCount(topTenTopics.length + 1);
  const created = (await saves(page)).map(save => save.path);
  expect(created.sort()).toEqual(topTenTopics.filter(topic => topic !== 'Comedies').map(topic => `Top 10/${topic}.md`).sort());
  await expect(grid.getByRole('region', { name: 'Top 10 Comedies' }).getByRole('textbox', { name: 'Top 10 Comedies number 1', exact: true })).toHaveValue('Airplane!');
});
