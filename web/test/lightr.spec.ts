import { expect, test, type Page } from '@playwright/test';
import { designBody, emptyDesign } from '../src/lightr.ts';

async function openLightr(page: Page) {
  const records = [
    {
      recordName: 'L1', recordType: 'Note', recordChangeTag: 't1', fields: {
        path: { value: 'Lightr/Sunset.md' }, modified: { value: 1000 }, pinned: { value: 0 },
        body: { value: designBody('Sunset', emptyDesign()) },
      },
    },
    {
      recordName: 'G1', recordType: 'Note', recordChangeTag: 't1', fields: {
        path: { value: 'Inbox/Grocery.md' }, modified: { value: 500 }, pinned: { value: 0 },
        body: { value: '# Grocery list\n' },
      },
    },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Lightr: 'flame' }, integrationFolders: ['Lightr'] }) } } };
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
        deleteRecords: async list => ({ records: list }),
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Lightr', exact: true }).click();
  await expect(page.locator('.lightr')).toBeVisible();
  await expect(page.getByRole('tablist', { name: 'Wraps' }).getByRole('tab', { name: 'Sunset' })).toBeVisible();
  return { nav };
}

/** Dispatches a synthetic image paste event so clipboard tests work in headless CI. */
async function pasteImage(page: Page, name: string) {
  await page.evaluate(async fileName => {
    const canvas = document.createElement('canvas');
    canvas.width = 160;
    canvas.height = 120;
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#e0533c';
    ctx.fillRect(0, 0, 160, 120);
    const blob = await new Promise<Blob>(resolve => canvas.toBlob(made => resolve(made!), 'image/png'));
    const data = new DataTransfer();
    data.items.add(new File([blob], fileName, { type: 'image/png' }));
    window.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
  }, name);
}

const savedBodies = (page: Page) => page.evaluate(() => {
  const saves = (window as unknown as { saves?: { fields: { body: { value: string } } }[] }).saves ?? [];
  return saves.map(save => save.fields.body.value);
});

test('creates a wrap from New wrap, switches tabs, pastes an image, and opens the six-slot Letter sheet', async ({ page }) => {
  await openLightr(page);
  const tabs = page.getByRole('tablist', { name: 'Wraps' });
  await expect(tabs.getByRole('tab', { name: 'Sunset', selected: true })).toBeVisible();
  await expect(page.getByLabel('Wrap name')).toHaveValue('Sunset');

  await tabs.getByRole('button', { name: 'New wrap' }).click();
  await expect(tabs.getByRole('tab')).toHaveCount(2);
  await expect(tabs.getByRole('tab', { name: 'Untitled wrap' })).toBeVisible();

  await tabs.getByRole('tab', { name: 'Untitled wrap' }).click();
  await expect(tabs.getByRole('tab', { name: 'Untitled wrap', selected: true })).toBeVisible();
  await expect(page.getByLabel('Wrap name')).toHaveValue('Untitled wrap');

  await tabs.getByRole('tab', { name: 'Sunset' }).click();
  await expect(tabs.getByRole('tab', { name: 'Sunset', selected: true })).toBeVisible();
  await expect(page.getByLabel('Wrap name')).toHaveValue('Sunset');

  await tabs.getByRole('tab', { name: 'Untitled wrap' }).click();
  await expect(page.locator('.lightr-inspector')).toContainText('Copy an image, then paste it here to start.');
  await pasteImage(page, 'flame.png');
  await expect(page.locator('.lightr-inspector').getByRole('button', { name: 'flame.png' })).toBeVisible();
  await expect(page.locator('.lightr-inspector').getByRole('button', { name: 'Delete Layer' })).toBeVisible();
  await expect.poll(async () => (await savedBodies(page)).some(body => body.includes('"name":"flame.png"'))).toBe(true);

  await page.getByRole('group', { name: 'Workspace' }).getByRole('button', { name: 'Print Sheet' }).click();
  await expect(page.getByLabel('Six-slot Letter sheet preview')).toBeVisible();
  await expect(page.locator('.lightr-sheet-slots select')).toHaveCount(6);
  for (let slot = 1; slot <= 6; slot += 1) {
    await expect(page.getByLabel(`Slot ${slot}`)).toBeVisible();
  }
});

test('Lightr wraps stay out of All Notes', async ({ page }) => {
  const { nav } = await openLightr(page);
  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row')).toContainText('Grocery list');
  await expect(page.locator('.note-row', { hasText: 'Sunset' })).toHaveCount(0);
});
