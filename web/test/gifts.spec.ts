import { expect, test, type Page } from '@playwright/test';
import { configBody, emptyGift, giftBody, giftsConfigID } from '../src/gifts.ts';

const occasion = 'Holiday 2025';
const config = configBody({ currency: 'USD', tax: '8', occasions: [{ name: occasion, recipients: [{ name: 'Mom', budget: '150.00' }, { name: 'Sam', budget: '' }] }] });
const scarf = giftBody({ ...emptyGift(occasion, 'Mom'), title: 'Scarf', status: 'ordered', price: '40.00', store: 'Wool & Co' });
const kite = giftBody({ ...emptyGift(occasion, 'Sam'), title: 'Kite', status: 'idea', price: '12.00' });

async function openGifts(page: Page) {
  const configID = await giftsConfigID('Gifts');
  const records = [
    { recordName: configID, recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Gifts/_gifts.md' }, modified: { value: 900 }, pinned: { value: 0 }, body: { value: config } } },
    { recordName: 'S1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Gifts/Scarf.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: scarf } } },
    { recordName: 'K1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Gifts/Kite.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: kite } } },
    { recordName: 'G', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Inbox/Grocery.md' }, modified: { value: 50 }, pinned: { value: 0 }, body: { value: '# Grocery list\n' } } },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Gifts'] }) } } };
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
  await page.goto('/');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Gifts', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const board = page.getByRole('region', { name: 'Gifts' });
  await expect(board.locator('.gifts-card')).toHaveCount(2);
  return { nav, board, configID };
}

type Save = { recordName: string; fields: { path: { value: string }; body: { value: string } } };
const saves = (page: Page) => page.evaluate(() => (window as unknown as { saves?: Save[] }).saves ?? []);
const lastBody = async (page: Page, path: string) => (await saves(page)).filter(save => save.fields.path.value === path).at(-1)?.fields.body.value ?? '';

test('the board shows budget against spent with tax, and gift notes stay out of All Notes', async ({ page }) => {
  const { nav, board } = await openGifts(page);
  await expect(board.getByRole('combobox', { name: 'Occasion' })).toHaveValue(occasion);
  await expect(board.locator('.gifts-summary strong')).toHaveText('$43.20 spent of $150.00');
  await expect(board.getByRole('button', { name: /^Mom/ })).toContainText('$43.20 / $150.00');
  await expect(board.getByRole('region', { name: 'Ordered' })).toContainText('Scarf');
  await expect(board.getByRole('region', { name: 'Idea' })).toContainText('Kite');

  await board.getByRole('button', { name: /^Sam/ }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(1);
  await expect(board.locator('.gifts-card')).toContainText('Kite');

  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row')).toHaveCount(1);
  await expect(page.locator('.note-row')).toContainText('Grocery list');
  await expect(nav.getByRole('button', { name: /^All notes/ }).locator('.nav-count')).toHaveText('1');
});

test('a gift moves through the pipeline and saves its status', async ({ page }) => {
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: 'Move Scarf to To wrap' }).click();
  await expect.poll(() => lastBody(page, 'Gifts/Scarf.md')).toContain('status: to_wrap');
  await expect(board.getByRole('region', { name: 'To wrap' })).toContainText('Scarf');
  await board.getByRole('combobox', { name: 'Status for Kite' }).selectOption('to_buy');
  await expect.poll(() => lastBody(page, 'Gifts/Kite.md')).toContain('status: to_buy');
  await expect(board.locator('.gifts-summary')).toContainText('$12.96 still to buy');
});

test('an added gift escapes line breaks and fences so no value adds a key', async ({ page }) => {
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: 'Add gift' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add gift' });
  await dialog.getByLabel('Gift', { exact: true }).fill('Lego: --- set');
  await dialog.getByLabel('Recipient').fill('Mom');
  await dialog.getByLabel('Price').fill('$24.5');
  await dialog.getByLabel('Notes').fill('Two boxes\n---\nstatus: given');
  await dialog.getByRole('button', { name: 'Save gift' }).click();
  await expect(board.getByRole('region', { name: 'Idea' })).toContainText('Lego: --- set');
  const created = (await saves(page)).filter(save => save.fields.body.value.includes('Lego')).at(-1)!;
  const body = created.fields.body.value;
  expect(body).toContain('title: "Lego: --- set"');
  expect(body).toContain('notes: "Two boxes\\n---\\nstatus: given"');
  expect(body).toMatch(/^price: "?24\.50"?$/m);
  expect(body.match(/^status:/gm)).toHaveLength(1);
  expect(body.match(/^---$/gm)).toHaveLength(2);
});

test('copying last year copies recipients and budgets but not gifts', async ({ page }) => {
  const { board, configID } = await openGifts(page);
  const before = (await saves(page)).length;
  await board.getByRole('button', { name: "Copy last year's recipients and budgets" }).click();
  const dialog = page.getByRole('dialog', { name: 'Copy occasion' });
  await expect(dialog.getByLabel('Occasion name')).toHaveValue('Holiday 2026');
  await dialog.getByRole('button', { name: 'Copy' }).click();
  await expect(board.getByRole('combobox', { name: 'Occasion' })).toHaveValue('Holiday 2026');
  await expect(board.locator('.gifts-card')).toHaveCount(0);
  await expect(board.getByRole('button', { name: /^Mom/ })).toContainText('$0.00 / $150.00');
  const after = (await saves(page)).slice(before);
  expect(after).toHaveLength(1);
  expect(after[0].recordName).toBe(configID);
  expect(after[0].fields.body.value).toContain('## Holiday 2026\n- Mom: 150.00\n- Sam\n');
  expect(after[0].fields.body.value).toContain('## Holiday 2025\n- Mom: 150.00\n- Sam\n');
});
