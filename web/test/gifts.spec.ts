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
      publicCloudDatabase: {
        saveRecords: async record => {
          (window.tickets ||= []).push(record);
          return { records: [{ ...record, recordChangeTag: 'p1' }] };
        },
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

const thumb = 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAP////////////////////////////////////////////////////////////////////////////////////8=';

test('a product link fills in the gift through the proxy and saves the thumbnail, availability, and check time', async ({ page }) => {
  const asked: { ticket: string; url: string }[] = [];
  await page.route('**/api/unfurl', async route => {
    asked.push(route.request().postDataJSON());
    await route.fulfill({ json: { state: 'ready', url: 'https://shop.test/products/blue-mug', product: { title: 'Blue Mug', image: thumb, price: '24.00', currency: 'CAD', availability: 'in_stock', store: 'Mug Shop' } } });
  });
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: 'Add gift' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add gift' });
  await dialog.getByLabel('Link').fill('https://shop.test/products/blue-mug?utm_source=news&fbclid=abc');
  await dialog.getByRole('button', { name: 'Fill in' }).click();
  await expect(dialog.getByRole('status')).toHaveText('Filled in from Mug Shop. Check the details before saving.');
  await expect(dialog.getByLabel('Gift', { exact: true })).toHaveValue('Blue Mug');
  await expect(dialog.getByLabel('Store')).toHaveValue('Mug Shop');
  await expect(dialog.getByLabel('Price')).toHaveValue('24.00');
  await expect(dialog.getByLabel('Currency', { exact: true })).toHaveValue('CAD');
  await expect(dialog.getByLabel('Availability')).toHaveValue('in_stock');
  await expect(dialog.getByLabel('Link')).toHaveValue('https://shop.test/products/blue-mug');
  await expect(dialog.locator('img.gifts-thumb')).toHaveAttribute('src', thumb);
  await expect(dialog.getByText(/^Price and availability as of /)).toBeVisible();

  expect(asked).toHaveLength(1);
  expect(asked[0].url).toBe('https://shop.test/products/blue-mug');
  const tickets = await page.evaluate(() => (window as unknown as { tickets?: { recordName: string; fields: { note: { value: string } } }[] }).tickets ?? []);
  expect(tickets.map(ticket => ticket.fields.note.value)).toEqual(['gifts-unfurl']);
  expect(asked[0].ticket).toBe(tickets[0].recordName);

  await dialog.getByRole('button', { name: 'Save gift' }).click();
  await expect(board.getByRole('region', { name: 'Idea' })).toContainText('Blue Mug');
  await expect(board.locator('.gifts-card img.gifts-thumb')).toHaveAttribute('src', thumb);
  const body = (await saves(page)).filter(save => save.fields.body.value.includes('Blue Mug')).at(-1)!.fields.body.value;
  expect(body).toContain('url: https://shop.test/products/blue-mug\n');
  expect(body).toContain('currency: CAD\navailability: in_stock\nchecked_at: ');
  expect(body).toContain(`image: ${thumb}\n`);
  expect(body.match(/^---$/gm)).toHaveLength(2);
});

test('an Amazon link opens manual entry with the address and store, without calling the proxy', async ({ page }) => {
  let calls = 0;
  await page.route('**/api/unfurl', async route => { calls += 1; await route.fulfill({ status: 500, body: '' }); });
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: 'Add gift' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add gift' });
  await dialog.getByLabel('Link').fill('https://www.amazon.com/dp/B000123/ref=sr_1_1?tag=someone-20&th=1');
  await dialog.getByRole('button', { name: 'Fill in' }).click();
  await expect(dialog.getByRole('status')).toHaveText("amazon.com doesn't share product details, so enter them below.");
  await expect(dialog.getByLabel('Link')).toHaveValue('https://www.amazon.com/dp/B000123?th=1');
  await expect(dialog.getByLabel('Store')).toHaveValue('amazon.com');
  await expect(dialog.getByRole('alert')).toHaveCount(0);
  await dialog.getByLabel('Gift', { exact: true }).fill('Headphones');
  await dialog.getByLabel('Price').fill('89.99');
  await dialog.getByRole('button', { name: 'Save gift' }).click();
  await expect(board.getByRole('region', { name: 'Idea' })).toContainText('Headphones');
  expect(calls).toBe(0);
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

test('export CSV then import into a new occasion preserves recipients, prices, statuses, URLs, and hidden_where', async ({ page }) => {
  const { board } = await openGifts(page);

  await board.getByRole('button', { name: 'Export CSV' }).click();
  const exportDialog = page.getByRole('dialog', { name: 'Export CSV' });
  const [download] = await Promise.all([
    page.waitForEvent('download'),
    exportDialog.getByRole('button', { name: 'Download CSV' }).click(),
  ]);
  const stream = await download.createReadStream();
  const chunks: Buffer[] = [];
  for await (const chunk of stream) chunks.push(Buffer.from(chunk));
  const csvText = Buffer.concat(chunks).toString('utf8');
  expect(csvText).toContain('recipient,occasion,title,status,price,currency,store,url,hidden_where,notes');
  expect(csvText).toContain('Mom,Holiday 2025,Scarf,ordered,40.00,USD,Wool & Co');

  // Import a Google Sheets style CSV with embedded newlines and hidden_where
  await board.getByRole('button', { name: 'Import CSV' }).click();
  const importDialog = page.getByRole('dialog', { name: 'Import CSV' });
  const sheetCsv = 'For,Gift Idea,Cost,Purchased,Product Link,Hiding Spot,Notes\nDad,Coffee Grinder,$79.50,Yes,https://coffee.test/g,Garage shelf,"Burr grinder\nMedium roast"\n';
  await importDialog.getByLabel('CSV file').setInputFiles({
    name: 'sheet.csv',
    mimeType: 'text/csv',
    buffer: Buffer.from(sheetCsv, 'utf8'),
  });
  await expect(importDialog.getByRole('status')).toContainText('1 gift ready to import');
  await importDialog.getByRole('button', { name: 'Import 1' }).click();
  await expect(board.getByRole('region', { name: 'Ordered' })).toContainText('Coffee Grinder');
  const created = (await saves(page)).filter(save => save.fields.body.value.includes('Coffee Grinder')).at(-1)!;
  expect(created.fields.body.value).toContain('recipient: Dad');
  expect(created.fields.body.value).toContain('price: "79.50"');
  expect(created.fields.body.value).toContain('hidden_where: Garage shelf');
  expect(created.fields.body.value).toContain('url: https://coffee.test/g');
  expect(created.fields.body.value).toContain('notes: "Burr grinder\\nMedium roast"');
});

test('a malformed CSV shows an inline summary and changes no existing gift', async ({ page }) => {
  const { board } = await openGifts(page);
  const before = (await saves(page)).length;
  await board.getByRole('button', { name: 'Import CSV' }).click();
  const importDialog = page.getByRole('dialog', { name: 'Import CSV' });
  const badCsv = 'recipient,title,price,url\nMom,,10.00,\nDad,Watch,not-a-number,\n';
  await importDialog.getByLabel('CSV file').setInputFiles({
    name: 'bad.csv',
    mimeType: 'text/csv',
    buffer: Buffer.from(badCsv, 'utf8'),
  });
  await expect(importDialog.getByRole('status')).toContainText('0 gifts ready to import');
  await expect(importDialog.getByRole('status')).toContainText('Row 2: Missing gift title');
  await expect(importDialog.getByRole('status')).toContainText('Row 3: Invalid price');
  await expect(importDialog.getByRole('button', { name: 'Import 0' })).toBeDisabled();
  await importDialog.getByRole('button', { name: 'Cancel' }).click();
  expect((await saves(page)).length).toBe(before);
  await expect(board.locator('.gifts-card')).toHaveCount(2);
});
