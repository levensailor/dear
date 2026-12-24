import { expect, test, type Page } from '@playwright/test';
import { configBody, emptyGift, freshConfig, giftBody, giftsConfigID } from '../src/gifts.ts';

const holiday = 'Holiday 2025';
const holidayConfig = configBody({ currency: 'USD', tax: '8', lists: [{ name: holiday, date: '', budget: '', recipients: [{ name: 'Mom', budget: '150.00' }, { name: 'Sam', budget: '' }] }] });
const scarf = giftBody({ ...emptyGift(holiday, 'Mom'), title: 'Scarf', status: 'ordered', price: '40.00', store: 'Wool & Co' });
const kite = giftBody({ ...emptyGift(holiday, 'Sam'), title: 'Kite', status: 'idea', price: '12.00' });
const thumb = 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAP////////////////////////////////////////////////////////////////////////////////////8=';

type Seed = { config: string; gifts: { id: string; path: string; body: string }[] };
const holidayBoard: Seed = { config: holidayConfig, gifts: [{ id: 'S1', path: 'Gifts/Scarf.md', body: scarf }, { id: 'K1', path: 'Gifts/Kite.md', body: kite }] };
const newBoard: Seed = { config: configBody(freshConfig()), gifts: [] };

async function openGifts(page: Page, seed: Seed = holidayBoard) {
  const configID = await giftsConfigID('Gifts');
  const records = [
    { recordName: configID, recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Gifts/_gifts.md' }, modified: { value: 900 }, pinned: { value: 0 }, body: { value: seed.config } } },
    ...seed.gifts.map((gift, index) => ({ recordName: gift.id, recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: gift.path }, modified: { value: 1000 + index }, pinned: { value: 0 }, body: { value: gift.body } } })),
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
  if (seed.gifts.length) await expect(board.locator('.gifts-card')).toHaveCount(seed.gifts.length);
  else await expect(board.getByRole('heading', { level: 3 })).toBeVisible();
  return { nav, board, configID };
}

type Save = { recordName: string; fields: { path: { value: string }; body: { value: string } } };
const saves = (page: Page) => page.evaluate(() => (window as unknown as { saves?: Save[] }).saves ?? []);
const lastBody = async (page: Page, path: string) => (await saves(page)).filter(save => save.fields.path.value === path).at(-1)?.fields.body.value ?? '';
const bodyWith = async (page: Page, text: string) => (await saves(page)).filter(save => save.fields.body.value.includes(text)).at(-1)?.fields.body.value ?? '';
const pasteOnBoard = (page: Page, text: string) => page.evaluate(value => {
  const data = new DataTransfer();
  data.setData('text/plain', value);
  document.body.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
}, text);
const openMenu = async (page: Page, item: string) => {
  await page.getByRole('button', { name: 'List options' }).click();
  await page.getByRole('menuitem', { name: item }).click();
};

test('a new library starts on My wish list with no holiday, and explains paste-to-add', async ({ page }) => {
  const { board } = await openGifts(page, newBoard);
  await expect(board.getByRole('combobox', { name: 'List' })).toHaveValue('My wish list');
  await expect(board.getByRole('heading', { name: 'Nothing on My wish list yet' })).toBeVisible();
  await expect(board.locator('.gifts-paste-zone')).toContainText('Copy a product link, then press');
  await expect(board.getByRole('button', { name: 'Add item' })).toBeVisible();
  await expect(board.getByRole('button', { name: 'Paste link' })).toBeVisible();
  await expect(board).not.toContainText(/holiday|christmas|occasion/i);
  await expect(board.getByRole('meter')).toHaveCount(0);
});

test('pasting a product link anywhere on the board adds a filled-in item to the current list', async ({ page }) => {
  const asked: { url: string }[] = [];
  await page.route('**/api/unfurl', async route => {
    asked.push(route.request().postDataJSON());
    await route.fulfill({ json: { state: 'ready', url: 'https://shop.test/products/blue-mug', product: { title: 'Blue Mug', image: thumb, price: '24.00', currency: 'USD', availability: 'in_stock', store: 'Mug Shop' } } });
  });
  const { board } = await openGifts(page, newBoard);
  await pasteOnBoard(page, 'Look at this https://shop.test/products/blue-mug?utm_source=news&fbclid=abc');
  await expect(board.locator('.gifts-card')).toHaveCount(1);
  const card = board.locator('.gifts-card');
  await expect(card).toContainText('Blue Mug');
  await expect(card).toContainText('Mug Shop');
  await expect(card).toContainText('$24.00');
  await expect(card).toContainText('In stock');
  await expect(card).toContainText(/as of /);
  await expect(card.locator('.gifts-card-media img')).toHaveAttribute('src', thumb);
  await expect(board.getByRole('status').first()).toHaveText('Added Blue Mug to My wish list.');
  expect(asked.map(item => item.url)).toEqual(['https://shop.test/products/blue-mug']);
  const body = await bodyWith(page, 'Blue Mug');
  expect(body).toContain('occasion: My wish list\nstatus: idea\n');
  expect(body).toContain('url: https://shop.test/products/blue-mug\n');
  expect(body).toMatch(/^added: \d{4}-\d{2}-\d{2}T/m);
  expect(body.match(/^---$/gm)).toHaveLength(2);
});

test('pasting an Amazon link adds the item named from its address without calling the proxy', async ({ page }) => {
  let calls = 0;
  await page.route('**/api/unfurl', async route => { calls += 1; await route.fulfill({ status: 500, body: '' }); });
  const { board } = await openGifts(page, newBoard);
  await pasteOnBoard(page, 'https://www.amazon.com/Sony-WH-1000XM5-Canceling-Headphones/dp/B09XS7JWHH?th=1&tag=someone-20');
  await expect(board.locator('.gifts-card')).toContainText('Sony WH 1000XM5 Canceling Headphones');
  await expect(board.locator('.gifts-card')).toContainText('No price yet');
  await expect(board.getByRole('status').first()).toContainText("amazon.com doesn't share details, so open the item to add its price.");
  expect(calls).toBe(0);
  expect(await bodyWith(page, 'Sony')).toContain('store: amazon.com\n');
});

test('pasting into a text field types the link instead of adding an item', async ({ page }) => {
  const { board } = await openGifts(page, newBoard);
  await board.getByRole('button', { name: 'Add item' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add item' });
  await dialog.getByLabel('Item', { exact: true }).focus();
  await page.evaluate(() => {
    const data = new DataTransfer();
    data.setData('text/plain', 'https://shop.test/p/1');
    document.activeElement!.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
  });
  await dialog.getByRole('button', { name: 'Cancel' }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(0);
});

test('Holiday data carries over: the list, its people, prices, statuses, and budget stay', async ({ page }) => {
  const { nav, board } = await openGifts(page);
  await expect(board.getByRole('combobox', { name: 'List' })).toHaveValue(holiday);
  await expect(board.locator('.gifts-budget strong')).toHaveText('$43.20 spent of $150.00');
  await expect(board.getByRole('meter', { name: 'Spent of budget' })).toBeVisible();
  const segments = board.getByRole('group', { name: 'Show items' });
  await expect(segments.getByRole('button', { name: 'All 2' })).toHaveAttribute('aria-pressed', 'true');
  await expect(segments.getByRole('button', { name: 'Wanted 1' })).toBeVisible();
  await expect(segments.getByRole('button', { name: 'Purchased 1' })).toBeVisible();
  await expect(segments.getByRole('button', { name: 'Received / Given 0' })).toBeVisible();

  await segments.getByRole('button', { name: /^Wanted/ }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(1);
  await expect(board.locator('.gifts-card')).toContainText('Kite');
  await expect(board.locator('.gifts-card')).toContainText('For Sam');

  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row')).toHaveCount(1);
  await expect(page.locator('.note-row')).toContainText('Grocery list');
});

test('each card steps Wanted → Purchased → Given and saves a status old clients read', async ({ page }) => {
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: 'Mark purchased: Kite' }).click();
  await expect.poll(() => lastBody(page, 'Gifts/Kite.md')).toContain('status: ordered');
  await board.getByRole('button', { name: 'Mark given: Scarf' }).click();
  await expect.poll(() => lastBody(page, 'Gifts/Scarf.md')).toContain('status: given');
  await expect(board.locator('.gifts-budget strong')).toHaveText('$56.16 spent of $150.00');

  await board.getByRole('switch', { name: 'Show purchased' }).uncheck();
  await expect(board.locator('.gifts-card')).toHaveCount(0);
  await expect(board.getByText('No items match these filters.')).toBeVisible();
  await board.getByRole('button', { name: 'Show every item' }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(2);
});

test('the editor keeps wrapping and hiding in a collapsed Gift details section', async ({ page }) => {
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: /^Scarf/ }).click();
  const dialog = page.getByRole('dialog', { name: 'Edit item' });
  await expect(dialog.getByRole('radio', { name: 'Purchased' })).toBeChecked();
  await expect(dialog.getByLabel('Hidden where')).toBeHidden();
  await dialog.getByText('Gift details').click();
  await dialog.getByLabel('Hidden where').fill('Hall closet');
  await dialog.getByLabel('Wrapped').check();
  await dialog.getByRole('button', { name: 'Save item' }).click();
  const body = await lastBody(page, 'Gifts/Scarf.md');
  expect(body).toContain('status: wrapped');
  expect(body).toContain('hidden_where: Hall closet');
  await expect(board.getByRole('button', { name: 'Mark given: Scarf' })).toBeVisible();
});

test('an added item saves priority and quantity, and escapes line breaks and fences so no value adds a key', async ({ page }) => {
  const { board } = await openGifts(page, newBoard);
  await board.getByRole('button', { name: 'Add item' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add item' });
  await dialog.getByLabel('Item', { exact: true }).fill('Lego: --- set');
  await dialog.getByLabel('Price').fill('$24.5');
  await dialog.getByLabel('Quantity').fill('2');
  await dialog.getByRole('radio', { name: 'Must have' }).check();
  await dialog.getByLabel('Notes').fill('Two boxes\n---\nstatus: given');
  await dialog.getByRole('button', { name: 'Save item' }).click();
  const card = board.locator('.gifts-card');
  await expect(card).toContainText('Lego: --- set');
  await expect(card).toContainText('Must have');
  await expect(card).toContainText('Qty 2');
  const body = await bodyWith(page, 'Lego');
  expect(body).toContain('title: "Lego: --- set"');
  expect(body).toContain('notes: "Two boxes\\n---\\nstatus: given"');
  expect(body).toMatch(/^price: "?24\.50"?$/m);
  expect(body).toContain('priority: must\nquantity: 2\n');
  expect(body.match(/^status:/gm)).toHaveLength(1);
  expect(body.match(/^---$/gm)).toHaveLength(2);
});

test('a product link in the editor fills in the item through the proxy', async ({ page }) => {
  const asked: { ticket: string; url: string }[] = [];
  await page.route('**/api/unfurl', async route => {
    asked.push(route.request().postDataJSON());
    await route.fulfill({ json: { state: 'ready', url: 'https://shop.test/products/blue-mug', product: { title: 'Blue Mug', image: thumb, price: '24.00', currency: 'CAD', availability: 'in_stock', store: 'Mug Shop' } } });
  });
  const { board } = await openGifts(page);
  await board.getByRole('button', { name: 'Add item' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add item' });
  await dialog.getByLabel('Link').fill('https://shop.test/products/blue-mug?utm_source=news&fbclid=abc');
  await dialog.getByRole('button', { name: 'Fill in' }).click();
  await expect(dialog.getByRole('status')).toHaveText('Filled in from Mug Shop. Check the details before saving.');
  await expect(dialog.getByLabel('Item', { exact: true })).toHaveValue('Blue Mug');
  await expect(dialog.getByLabel('Store')).toHaveValue('Mug Shop');
  await expect(dialog.getByLabel('Price')).toHaveValue('24.00');
  await expect(dialog.getByLabel('Currency', { exact: true })).toHaveValue('CAD');
  await expect(dialog.getByLabel('Availability')).toHaveValue('in_stock');
  await expect(dialog.getByLabel('Link')).toHaveValue('https://shop.test/products/blue-mug');
  await expect(dialog.locator('img.gifts-thumb-large')).toHaveAttribute('src', thumb);
  await expect(dialog.getByText(/^Price and availability as of /)).toBeVisible();

  expect(asked).toHaveLength(1);
  const tickets = await page.evaluate(() => (window as unknown as { tickets?: { recordName: string; fields: { note: { value: string } } }[] }).tickets ?? []);
  expect(tickets.map(ticket => ticket.fields.note.value)).toEqual(['gifts-unfurl']);
  expect(asked[0].ticket).toBe(tickets[0].recordName);

  await dialog.getByRole('button', { name: 'Save item' }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(3);
  const body = await bodyWith(page, 'Blue Mug');
  expect(body).toContain(`occasion: ${holiday}\n`);
  expect(body).toContain('currency: CAD\navailability: in_stock\nchecked_at: ');
  expect(body).toContain(`image: ${thumb}\n`);
});

test('secondary actions live in the labeled ⋯ menu, which the keyboard can drive', async ({ page }) => {
  const { board } = await openGifts(page);
  const trigger = board.getByRole('button', { name: 'List options' });
  await expect(trigger).toHaveAttribute('aria-haspopup', 'menu');
  await trigger.focus();
  await page.keyboard.press('Enter');
  const menu = page.getByRole('menu', { name: 'List options' });
  await expect(menu.getByRole('menuitem')).toHaveText(['Edit list…', 'Duplicate list…', 'Tax and currency…', 'Import CSV…', 'Export CSV…', 'Delete list…']);
  await expect(menu.getByRole('menuitem', { name: 'Edit list…' })).toBeFocused();
  await page.keyboard.press('ArrowDown');
  await expect(menu.getByRole('menuitem', { name: 'Duplicate list…' })).toBeFocused();
  await page.keyboard.press('End');
  await expect(menu.getByRole('menuitem', { name: 'Delete list…' })).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(menu).toBeHidden();
  await expect(trigger).toBeFocused();
});

test('Duplicate list copies people and budgets but not items', async ({ page }) => {
  const { board, configID } = await openGifts(page);
  const before = (await saves(page)).length;
  await openMenu(page, 'Duplicate list…');
  const dialog = page.getByRole('dialog', { name: 'Duplicate list' });
  await expect(dialog.getByLabel('List name')).toHaveValue('Holiday 2026');
  await dialog.getByRole('button', { name: 'Duplicate' }).click();
  await expect(board.getByRole('combobox', { name: 'List' })).toHaveValue('Holiday 2026');
  await expect(board.locator('.gifts-card')).toHaveCount(0);
  const after = (await saves(page)).slice(before);
  expect(after).toHaveLength(1);
  expect(after[0].recordName).toBe(configID);
  expect(after[0].fields.body.value).toContain('## Holiday 2026\n- Mom: 150.00\n- Sam\n');
  expect(after[0].fields.body.value).toContain('## Holiday 2025\n- Mom: 150.00\n- Sam\n');
});

test('a new list can have a date and budget, and the meter shows only with a budget', async ({ page }) => {
  const { board, configID } = await openGifts(page, newBoard);
  await board.getByRole('button', { name: 'New list' }).click();
  const dialog = page.getByRole('dialog', { name: 'New list' });
  await dialog.getByLabel('List name').fill('Wedding registry');
  await dialog.getByLabel('List date').fill('2027-06-12');
  await dialog.getByLabel('List budget').fill('500');
  await dialog.getByRole('button', { name: 'Create list' }).click();
  await expect(board.getByRole('combobox', { name: 'List' })).toHaveValue('Wedding registry');
  await expect(board.locator('.gifts-budget strong')).toHaveText('$0.00 spent of $500.00');
  await expect(board.locator('.gifts-sub')).toContainText('2027');
  await expect.poll(async () => (await saves(page)).filter(save => save.recordName === configID).at(-1)?.fields.body.value ?? '')
    .toContain('## Wedding registry\ndate: 2027-06-12\nbudget: 500.00\n');
  await board.getByRole('combobox', { name: 'List' }).selectOption('My wish list');
  await expect(board.getByRole('meter')).toHaveCount(0);
});

test('export CSV writes a list column, and import reads a sheet into the current list', async ({ page }) => {
  const { board } = await openGifts(page);
  await openMenu(page, 'Export CSV…');
  const exportDialog = page.getByRole('dialog', { name: 'Export CSV' });
  const [download] = await Promise.all([
    page.waitForEvent('download'),
    exportDialog.getByRole('button', { name: 'Download CSV' }).click(),
  ]);
  const chunks: Buffer[] = [];
  for await (const chunk of await download.createReadStream()) chunks.push(Buffer.from(chunk));
  const csvText = Buffer.concat(chunks).toString('utf8');
  expect(csvText).toContain('recipient,list,title,status,price,currency,store,url,hidden_where,notes,priority,quantity');
  expect(csvText).toContain('Mom,Holiday 2025,Scarf,ordered,40.00,USD,Wool & Co,,,,nice,1');

  await openMenu(page, 'Import CSV…');
  const importDialog = page.getByRole('dialog', { name: 'Import CSV' });
  const sheetCsv = 'For,Gift Idea,Cost,Purchased,Product Link,Hiding Spot,Notes\nDad,Coffee Grinder,$79.50,Yes,https://coffee.test/g,Garage shelf,"Burr grinder\nMedium roast"\n';
  await importDialog.getByLabel('CSV file').setInputFiles({ name: 'sheet.csv', mimeType: 'text/csv', buffer: Buffer.from(sheetCsv, 'utf8') });
  await expect(importDialog.getByRole('status')).toContainText('1 item ready to import');
  await importDialog.getByRole('button', { name: 'Import 1' }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(3);
  const body = await bodyWith(page, 'Coffee Grinder');
  expect(body).toContain('recipient: Dad');
  expect(body).toContain(`occasion: ${holiday}`);
  expect(body).toContain('status: ordered');
  expect(body).toContain('price: "79.50"');
  expect(body).toContain('hidden_where: Garage shelf');
  expect(body).toContain('notes: "Burr grinder\\nMedium roast"');
});

test('an older export with an occasion column still imports into that list', async ({ page }) => {
  const { board } = await openGifts(page);
  await openMenu(page, 'Import CSV…');
  const importDialog = page.getByRole('dialog', { name: 'Import CSV' });
  const oldCsv = 'recipient,occasion,title,status,price,currency,store,url,hidden_where,notes\nSam,Holiday 2025,Yo-yo,to_buy,5.00,USD,,,,\n';
  await importDialog.getByLabel('CSV file').setInputFiles({ name: 'old.csv', mimeType: 'text/csv', buffer: Buffer.from(oldCsv, 'utf8') });
  await expect(importDialog.getByRole('status')).toContainText('1 item ready to import');
  await importDialog.getByRole('button', { name: 'Import 1' }).click();
  await expect(board.locator('.gifts-card')).toHaveCount(3);
  const body = await bodyWith(page, 'Yo-yo');
  expect(body).toContain(`occasion: ${holiday}\nstatus: to_buy\n`);
});

test('a malformed CSV shows an inline summary and changes no existing item', async ({ page }) => {
  const { board } = await openGifts(page);
  const before = (await saves(page)).length;
  await openMenu(page, 'Import CSV…');
  const importDialog = page.getByRole('dialog', { name: 'Import CSV' });
  const badCsv = 'recipient,title,price,url\nMom,,10.00,\nDad,Watch,not-a-number,\n';
  await importDialog.getByLabel('CSV file').setInputFiles({ name: 'bad.csv', mimeType: 'text/csv', buffer: Buffer.from(badCsv, 'utf8') });
  await expect(importDialog.getByRole('status')).toContainText('0 items ready to import');
  await expect(importDialog.getByRole('status')).toContainText('Row 2: Missing item name');
  await expect(importDialog.getByRole('status')).toContainText('Row 3: Invalid price');
  await expect(importDialog.getByRole('button', { name: 'Import 0' })).toBeDisabled();
  await importDialog.getByRole('button', { name: 'Cancel' }).click();
  expect((await saves(page)).length).toBe(before);
  await expect(board.locator('.gifts-card')).toHaveCount(2);
});

test('Delete list moves its items to the Trash after confirming', async ({ page }) => {
  const { board } = await openGifts(page);
  await openMenu(page, 'Delete list…');
  const dialog = page.getByRole('dialog', { name: 'Delete list' });
  await expect(dialog).toContainText('Delete Holiday 2025? Its 2 items move to the Trash.');
  await dialog.getByRole('button', { name: 'Delete list' }).click();
  await expect(board.getByRole('combobox', { name: 'List' })).toHaveValue('My wish list');
  await expect(board.locator('.gifts-card')).toHaveCount(0);
});
