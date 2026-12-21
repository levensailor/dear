import { readFileSync } from 'node:fs';
import { expect, test, type Page } from '@playwright/test';

const guide = readFileSync(new URL('../../shared/welcome.md', import.meta.url), 'utf8');
const WELCOME_ID = 'DEAF0000-0000-4000-8000-000000000001';

type Record = { recordName: string; recordType: 'Note'; recordChangeTag: string; fields: { path: { value: string }; modified: { value: number }; pinned: { value: number }; body: { value: string } } };
const note = (id: string, path: string, body: string, modified = 1000): Record => ({
  recordName: id, recordType: 'Note', recordChangeTag: 't1',
  fields: { path: { value: path }, modified: { value: modified }, pinned: { value: 0 }, body: { value: body } },
});

async function signIn(page: Page, records: Record[]) {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: [] }) } } };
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
  await expect(page.getByRole('navigation', { name: 'Note collections' })).toBeVisible();
}

const saves = (page: Page) => page.evaluate(() => ((window as unknown as { saves?: { recordName: string; fields: { path: { value: string } } }[] }).saves ?? [])
  .map(save => ({ id: save.recordName, path: save.fields.path.value })));

test('someone with no notes signing in for the first time gets one guide', async ({ page }) => {
  await signIn(page, []);
  await expect.poll(() => saves(page)).toEqual([{ id: WELCOME_ID, path: 'Welcome to Dear.md' }]);
  await page.waitForTimeout(1500);
  expect(await saves(page)).toHaveLength(1);
});

test('a library with notes, even only in the Trash, never gets a new guide', async ({ page }) => {
  await signIn(page, [note('A1', '_Trash/Old list.md', '# Old list\n')]);
  await expect(page.getByText('Up to date with iCloud')).toBeVisible();
  await page.waitForTimeout(1500);
  expect(await saves(page)).toEqual([]);
});

test('extra guide copies move to the Trash and one guide stays', async ({ page }) => {
  const keep = '88A3B3D9-664E-4343-8FD6-337340EBD189';
  await signIn(page, [
    note('F75A0045-0376-4DE5-A1AA-12E85C08EA89', 'Welcome to Dear.md', guide),
    note(keep, 'Welcome to Dear 3.md', guide),
    note('DF6698ED-CD92-4554-B0C7-1105C9FC0082', 'Welcome to Dear 6.md', guide),
    note('B1', 'Groceries.md', '# Groceries\n'),
  ]);
  await expect.poll(async () => (await saves(page)).map(save => save.id).sort()).toEqual(['DF6698ED-CD92-4554-B0C7-1105C9FC0082', 'F75A0045-0376-4DE5-A1AA-12E85C08EA89']);
  for (const save of await saves(page)) expect(save.path.startsWith('_Trash/')).toBe(true);
  expect((await saves(page)).some(save => save.id === keep)).toBe(false);
});
