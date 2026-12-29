import { expect, test, type Page } from '@playwright/test';
import { countdownBody } from '../src/countdown.ts';

const soon = countdownBody({ name: 'Soon', date: '2099-01-02', icon: 'star' });
const later = countdownBody({ name: 'Later', date: '2099-06-01', icon: 'calendar' });
const past = countdownBody({ name: 'Yesterday', date: '2020-01-01', icon: 'bell' });

async function openCountdown(page: Page) {
  const records = [
    { recordName: 'C1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Countdown/Soon.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: soon } } },
    { recordName: 'C2', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Countdown/Later.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: later } } },
    { recordName: 'C3', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Countdown/Yesterday.md' }, modified: { value: 1002 }, pinned: { value: 0 }, body: { value: past } } },
    { recordName: 'G', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Inbox/Grocery.md' }, modified: { value: 50 }, pinned: { value: 0 }, body: { value: '# Grocery list\n' } } },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Countdown'] }) } } };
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
  await nav.getByRole('button', { name: 'Countdown', exact: true }).click();
}

test('countdown boxes sort soonest first and hide past events when asked', async ({ page }) => {
  await openCountdown(page);
  const board = page.getByRole('region', { name: 'Countdown' });
  await expect(board.getByRole('heading', { name: 'Countdown' })).toBeVisible();
  await expect(board.getByLabel('Hide past events')).not.toBeChecked();
  const names = board.locator('.countdown-name');
  await expect(names).toHaveText(['Soon', 'Later', 'Yesterday']);
  await expect(board.getByText('until').first()).toBeVisible();
  await board.getByLabel('Hide past events').check();
  await expect(names).toHaveText(['Soon', 'Later']);
  await board.getByRole('button', { name: 'Add countdown' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add countdown' });
  await dialog.getByLabel('Event name').fill('Trip');
  await dialog.getByLabel('Event date').fill('2099-12-31');
  await dialog.getByRole('option', { name: 'Star' }).click();
  await dialog.getByRole('button', { name: 'Save countdown' }).click();
  await expect(board.locator('.countdown-name')).toHaveText(['Soon', 'Later', 'Trip']);
});
