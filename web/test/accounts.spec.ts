import { expect, test, type Page } from '@playwright/test';

const history = ['2026-01:88.00', '2026-02:94.10', '2026-03:101.25', '2026-04:79.40', '2026-05:72.00', '2026-06:118.60', '2026-07:142.18', '2026-08:139.90', '2026-09:104.00', '2026-11:91.75', '2026-12:97.30'].join(',');
const power = `---\nprovider: "Progress Energy"\naccount: "123456"\nsignin: "https://example.com/power"\nautopay: yes\nbill: "142.18"\nbill_history: "${history}"\n---\n\n# Power\n`;
const blank = (title: string) => `---\nprovider: ""\naccount: ""\nsignin: ""\nautopay: no\nbill: ""\n---\n\n# ${title}\n`;

async function openAccounts(page: Page) {
  const titles = ['Power', 'Water', 'Mortgage/Rent', 'Gym', 'Internet'];
  const records = titles.map((title, index) => ({
    recordName: `A${index}`, recordType: 'Note', recordChangeTag: 't1',
    fields: { path: { value: `Accounts/${title.replace('/', '-')}.md` }, modified: { value: 1000 + index }, pinned: { value: 0 }, body: { value: index === 0 ? power : blank(title) } },
  }));
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Accounts'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => ({ records: [{ ...record, recordChangeTag: 't2' }] }),
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Accounts', exact: true }).click();
  const grid = page.locator('main .account-grid');
  await expect(grid.locator('.account-tile')).toHaveCount(5);
  return grid;
}

test('account tiles show the last payment with its month beside the amount, and the name uses the tile width', async ({ page }) => {
  const grid = await openAccounts(page);
  const power = grid.locator('.account-tile', { hasText: 'Power' });
  const front = power.locator('.account-body');
  await expect(front).toContainText('Progress Energy');
  await expect(front).toContainText('123456');
  await expect(power.getByRole('link', { name: 'Sign in' })).toHaveAttribute('href', 'https://example.com/power');
  await expect(front).toContainText('Last payment');
  await expect(power.locator('dd.gmail-amount')).toHaveText('97.30');
  await expect(front).not.toContainText('Entered');
  await expect(front).not.toContainText('142.18');
  await expect(front).not.toContainText('Gmail');
  await expect(power.getByRole('button', { name: 'Mark Power paid' })).toHaveCount(0);
  await expect(power.locator('.house-badge')).toHaveCount(0);
  await expect(power.locator('.account-autopay-pill')).toHaveText('Autopay');
  await expect(grid.locator('.account-tile', { hasText: 'Water' }).locator('.account-autopay-pill')).toHaveText('No autopay');
  const autopay = (await power.locator('.account-autopay-pill').boundingBox())!;
  const tileTop = (await power.boundingBox())!;
  const editTop = (await power.getByRole('button', { name: 'Edit Power' }).boundingBox())!;
  expect(autopay.x - tileTop.x).toBeLessThan(20);
  expect(autopay.y - tileTop.y).toBeLessThan(20);
  expect(Math.abs(autopay.y - editTop.y)).toBeLessThan(10);
  expect(autopay.x + autopay.width).toBeLessThan(editTop.x);

  const month = power.locator('.account-last-label .account-paid');
  await expect(month).toHaveText('Dec 2026');
  const label = (await power.locator('.account-last-label').boundingBox())!;
  const pill = (await month.boundingBox())!;
  const amount = (await power.locator('dd.gmail-amount').boundingBox())!;
  expect(Math.abs(pill.y - label.y)).toBeLessThan(8);
  expect(pill.x).toBeGreaterThan(label.x);
  expect(amount.y).toBeGreaterThan(pill.y);
  await expect(power.locator('.account-corner .account-paid')).toHaveCount(0);
  await expect(grid.locator('.account-tile', { hasText: 'Water' }).locator('.account-paid')).toHaveCount(0);

  const tile = (await power.boundingBox())!;
  const name = (await power.locator('.account-name').boundingBox())!;
  const edit = (await power.getByRole('button', { name: 'Edit Power' }).boundingBox())!;
  const close = (await power.getByRole('button', { name: 'Remove Power' }).boundingBox())!;
  expect(name.width).toBeGreaterThan(tile.width * 0.8);
  expect(name.y).toBeGreaterThan(edit.y);
  expect(name.y - (edit.y + edit.height)).toBeLessThan(12);
  expect(edit.x + edit.width).toBeLessThanOrEqual(close.x);
  expect(tile.x + tile.width - (close.x + close.width)).toBeLessThan(16);
  const mortgage = grid.locator('.account-tile', { hasText: 'Mortgage/Rent' }).locator('.account-name');
  const mortgageSize = await mortgage.evaluate(node => parseFloat(getComputedStyle(node).fontSize));
  const powerSize = await power.locator('.account-name').evaluate(node => parseFloat(getComputedStyle(node).fontSize));
  expect(mortgageSize).toBeLessThanOrEqual(powerSize);
  expect(await mortgage.evaluate(node => node.scrollWidth <= node.clientWidth + 1)).toBe(true);

  const value = await power.locator('dd').first().evaluate(node => parseFloat(getComputedStyle(node).fontSize));
  expect(value).toBeGreaterThanOrEqual(16);

  const add = grid.getByRole('button', { name: 'Add account' });
  const [tileShape, addShape] = await Promise.all([power.evaluate(node => getComputedStyle(node).borderRadius), add.evaluate(node => getComputedStyle(node).borderRadius)]);
  expect(addShape).toBe(tileShape);
  const water = (await grid.locator('.account-tile', { hasText: 'Water' }).boundingBox())!;
  const plus = (await add.boundingBox())!;
  expect(Math.abs(plus.width - water.width)).toBeLessThan(2);
  expect(plus.height / plus.width).toBeGreaterThan(0.6);
  expect(plus.height / plus.width).toBeLessThan(1.6);
});

test('the graph opens the payment history with a larger chart', async ({ page }) => {
  const grid = await openAccounts(page);
  const power = grid.locator('.account-tile', { hasText: 'Power' });
  const spark = power.getByRole('button', { name: 'Payment history for Power' });
  const tile = (await power.boundingBox())!;
  const graph = (await spark.boundingBox())!;
  expect(tile.x + tile.width - (graph.x + graph.width)).toBeLessThan(24);
  expect(tile.y + tile.height - (graph.y + graph.height)).toBeLessThan(24);
  await expect(grid.locator('.account-tile', { hasText: 'Water' }).locator('.bill-spark-button')).toHaveCount(0);

  await spark.click();
  const dialog = page.getByRole('dialog', { name: 'Power' });
  await expect(dialog).toBeVisible();
  const chart = dialog.getByRole('img', { name: 'Power payments from Jan 2026 to Dec 2026' });
  expect((await chart.boundingBox())!.width).toBeGreaterThan(graph.width * 3);
  const rows = dialog.locator('tbody tr');
  await expect(rows).toHaveCount(11);
  await expect(rows.first()).toContainText('Dec 2026');
  await expect(rows.first()).toContainText('97.30');
  await expect(rows.last()).toContainText('Jan 2026');
  await expect(dialog).not.toContainText('Oct 2026');
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
});

test('adding an account still saves its fields', async ({ page }) => {
  const grid = await openAccounts(page);
  await grid.getByRole('button', { name: 'Add account' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add account' });
  await dialog.getByLabel('Account name').fill('Phone');
  await dialog.getByLabel('Provider').fill('Carrier');
  await dialog.getByRole('button', { name: 'Save account' }).click();
  await expect(grid.getByRole('button', { name: 'Edit Phone' })).toBeVisible();
});

test('Sync Gmail and Configure Gmail are buttons, and a tile stays on its front', async ({ page }) => {
  const grid = await openAccounts(page);
  const sync = grid.getByRole('button', { name: 'Sync Gmail' });
  const configure = grid.getByRole('button', { name: 'Configure Gmail' });
  await expect(sync).toBeVisible();
  await expect(configure).toBeVisible();
  const syncBox = (await sync.boundingBox())!;
  expect(syncBox.height).toBeGreaterThan(24);
  await configure.click();
  const dialog = page.getByRole('dialog', { name: 'Configure Gmail' });
  await expect(dialog).toBeVisible();
  await expect(dialog.getByLabel('Bridge URL')).toBeVisible();
  await expect(dialog.getByLabel('Read token')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Connect Gmail' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);

  const power = grid.locator('.account-tile', { hasText: 'Power' });
  await power.locator('.account-name').click();
  await expect(power.locator('.account-body')).toContainText('Progress Energy');
  await expect(page.getByText('Payments found in Gmail, by month.')).toHaveCount(0);
});

test('Link bank and Sync bank sit beside the Gmail buttons', async ({ page }) => {
  const grid = await openAccounts(page);
  await expect(grid.getByRole('button', { name: 'Link bank' })).toBeVisible();
  await expect(grid.getByRole('button', { name: 'Sync bank' })).toBeVisible();
  await expect(grid.getByRole('button', { name: 'Sync Gmail' })).toBeVisible();
});
