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

test('account tiles show the last payment with its month, in larger type, beside a matching add tile', async ({ page }) => {
  const grid = await openAccounts(page);
  const power = grid.locator('.account-tile', { hasText: 'Power' });
  const front = power.locator('.account-body').first();
  await expect(front).toContainText('Progress Energy');
  await expect(front).toContainText('123456');
  await expect(power.getByRole('link', { name: 'Sign in' })).toHaveAttribute('href', 'https://example.com/power');
  await expect(front).toContainText('Last payment');
  await expect(power.locator('dd.gmail-amount')).toHaveText('97.30');
  await expect(front).not.toContainText('Entered');
  await expect(front).not.toContainText('142.18');
  await expect(front).not.toContainText('Gmail');

  const pill = power.getByRole('img', { name: 'Last payment Dec 2026' });
  await expect(pill).toHaveText('Dec 2026');
  const tile = (await power.boundingBox())!;
  const box = (await pill.boundingBox())!;
  const edit = (await power.getByRole('button', { name: 'Edit Power' }).boundingBox())!;
  const close = (await power.getByRole('button', { name: 'Remove Power' }).boundingBox())!;
  expect(box.y - tile.y).toBeLessThan(16);
  expect(box.x + box.width).toBeLessThanOrEqual(edit.x);
  expect(edit.x + edit.width).toBeLessThanOrEqual(close.x);
  expect(tile.x + tile.width - (close.x + close.width)).toBeLessThan(16);
  await expect(grid.locator('.account-tile', { hasText: 'Water' }).locator('.account-paid')).toHaveCount(0);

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

test('an account card flips to the Gmail payments on its back', async ({ page }) => {
  const grid = await openAccounts(page);
  const power = grid.locator('.account-tile', { hasText: 'Power' });
  await expect(power.locator('.account-body').first()).toContainText('Progress Energy');
  await power.click({ position: { x: 28, y: 88 } });
  await expect(power.getByText('Payments found in Gmail, by month.')).toBeVisible();
  await expect(power.locator('.account-back')).toContainText('Dec 2026');
  await expect(power.locator('.account-back')).toContainText('97.30');
  await power.locator('.account-back').locator('p').first().click();
  await expect(power.locator('.account-body').first().getByText('Progress Energy')).toBeVisible();
});
