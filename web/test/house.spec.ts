import { expect, test, type Page } from '@playwright/test';
import { addInterval, daysBetween, houseBadge, houseBody, houseLabel, todayISO } from '../src/house.ts';

const today = todayISO();
const airDone = addInterval(today, -3, 'month');
const air = houseBody({ name: 'Replace air filter', room: 'Heating and cooling', every: 3, unit: 'month', done: airDone });
const fridge = houseBody({ name: 'Replace water filter in fridge', room: 'Kitchen', every: 6, unit: 'month', done: today });
const longName = 'Check every subscription and streaming service and cancel the ones nobody in the house still uses';
const long = houseBody({ name: longName, room: 'Paperwork', every: 1, unit: 'year', done: today });

async function openHouse(page: Page) {
  const records = [
    { recordName: 'H1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'House/Replace air filter.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: air } } },
    { recordName: 'H2', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'House/Replace water filter in fridge.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: fridge } } },
    { recordName: 'H3', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: `House/${longName}.md` }, modified: { value: 1002 }, pinned: { value: 0 }, body: { value: long } } },
    { recordName: 'G', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Inbox/Grocery.md' }, modified: { value: 50 }, pinned: { value: 0 }, body: { value: '# Grocery list\n' } } },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['House'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') { window.created = record; (window.saves ||= []).push(record); }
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
  await nav.getByRole('button', { name: 'House', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const grid = page.locator('main .account-grid');
  await expect(grid.locator('.house-tile')).toHaveCount(3);
  return { nav, grid };
}

const lastBody = (page: Page, path: string) => page.evaluate(target => {
  const saves = (window as unknown as { saves?: { fields: { path: { value: string }; body: { value: string } } }[] }).saves ?? [];
  return saves.filter(save => save.fields.path.value === target).at(-1)?.fields.body.value ?? '';
}, path);

test('house tiles are compact, count down in the corner, and reset to today', async ({ page }) => {
  const { nav, grid } = await openHouse(page);
  const columns = await grid.evaluate(node => getComputedStyle(node).gridTemplateColumns.split(' ').filter(Boolean).length);
  expect(columns).toBeGreaterThanOrEqual(5);
  const tiles = grid.locator('.house-tile');
  const first = tiles.first();
  expect((await first.boundingBox())!.height).toBeLessThan(200);

  const airDays = daysBetween(today, addInterval(airDone, 3, 'month'));
  const badge = first.getByRole('img', { name: houseLabel(airDays, 'month') });
  await expect(badge).toHaveText(houseBadge(airDays));
  const tile = (await first.boundingBox())!;
  const reset = (await first.getByRole('button', { name: 'Reset Replace air filter' }).boundingBox())!;
  const close = (await first.getByRole('button', { name: 'Remove Replace air filter' }).boundingBox())!;
  const corner = (await badge.boundingBox())!;
  const name = (await first.locator('.house-name').boundingBox())!;
  for (const control of [reset, close, corner]) {
    expect(control.y - tile.y).toBeLessThan(18);
    expect(control.y + control.height).toBeLessThanOrEqual(name.y);
  }
  expect(reset.x - tile.x).toBeLessThan(18);
  expect(tile.x + tile.width - (close.x + close.width)).toBeLessThan(18);
  expect(corner.x).toBeGreaterThan(reset.x + reset.width);
  expect(corner.x + corner.width).toBeLessThanOrEqual(close.x);
  const inner = await first.evaluate(node => { const style = getComputedStyle(node); return node.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight); });
  expect(Math.abs(name.width - inner)).toBeLessThan(2);
  await expect(tiles.nth(1).locator('.house-badge')).toHaveText(houseBadge(daysBetween(today, addInterval(today, 6, 'month'))));

  await expect(first.getByRole('button', { name: /done/i })).toHaveCount(0);
  await first.getByRole('button', { name: 'Reset Replace air filter' }).click();
  await expect.poll(() => lastBody(page, 'House/Replace air filter.md')).toContain(`done: "${today}"`);
  await expect(grid.locator('.house-badge').filter({ hasText: houseBadge(daysBetween(today, addInterval(today, 3, 'month'))) })).toHaveCount(1);

  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row')).toContainText('Grocery list');
  await expect(page.getByRole('button', { name: 'Edit Replace air filter' })).toHaveCount(0);
});

test('the two wheels set how often and save as soon as they settle', async ({ page }) => {
  const { grid } = await openHouse(page);
  const tile = grid.locator('.house-tile', { hasText: 'Replace water filter in fridge' });
  const every = tile.getByRole('listbox', { name: 'How many for Replace water filter in fridge' });
  const unit = tile.getByRole('listbox', { name: 'Days, weeks, months, or years for Replace water filter in fridge' });
  await expect(every.getByRole('option')).toHaveText(['1', '2', '3', '4', '5', '6', '7', '8', '9', '10']);
  await expect(unit.getByRole('option')).toHaveText(['Days', 'Weeks', 'Months', 'Years']);
  await expect(every.getByRole('option', { selected: true })).toHaveText('6');
  await expect(unit.getByRole('option', { selected: true })).toHaveText('Months');

  await every.getByRole('option', { name: '5' }).click();
  await expect.poll(() => lastBody(page, 'House/Replace water filter in fridge.md')).toMatch(/every: 5\nunit: month/);
  await unit.getByRole('option', { name: 'Weeks' }).click();
  await expect.poll(() => lastBody(page, 'House/Replace water filter in fridge.md')).toMatch(/every: 5\nunit: week/);
  await expect(every.getByRole('option', { selected: true })).toHaveText('5');

  await every.focus();
  await page.keyboard.press('ArrowDown');
  await expect.poll(() => lastBody(page, 'House/Replace water filter in fridge.md')).toMatch(/every: 6\nunit: week/);
  await expect(tile.locator('.house-badge')).toHaveText(houseBadge(daysBetween(today, addInterval(today, 6, 'week'))));
});

test('adding a chore still takes a name, room, and schedule', async ({ page }) => {
  const { grid } = await openHouse(page);
  await grid.getByRole('button', { name: 'Add chore' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add chore' });
  await dialog.getByLabel('Chore name').fill('Water the plants');
  await dialog.getByLabel('Room').fill('Living spaces');
  await dialog.getByLabel('Every').fill('2');
  await dialog.getByLabel('Unit').selectOption('week');
  await dialog.getByRole('button', { name: 'Save chore' }).click();
  await expect(grid.getByRole('button', { name: 'Edit Water the plants' })).toBeVisible();
  const body = await lastBody(page, 'House/Water the plants.md');
  expect(body).toContain('every: 2');
  expect(body).toContain('unit: week');
  expect(body).toContain('# Water the plants');
});

test('a chore name always shows in full, and a longer name gets a smaller font', async ({ page }) => {
  const { grid } = await openHouse(page);
  const measure = (title: string) => grid.locator('.house-tile', { hasText: title }).locator('.house-name').evaluate(node => ({
    size: parseFloat(getComputedStyle(node).fontSize),
    clipped: node.scrollHeight > node.clientHeight + 1 || node.scrollWidth > node.clientWidth + 1,
  }));
  const short = await measure('Replace air filter');
  const middle = await measure('Replace water filter in fridge');
  const longest = await measure(longName);
  expect(short.size).toBe(18);
  expect(longest.size).toBeLessThan(middle.size);
  expect(longest.size).toBeGreaterThanOrEqual(10);
  for (const fit of [short, middle, longest]) expect(fit.clipped).toBe(false);
  await expect(grid.locator('.house-tile', { hasText: longName }).locator('.house-name')).toHaveText(longName);
});
