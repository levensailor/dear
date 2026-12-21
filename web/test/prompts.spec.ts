import { expect, test, type Page } from '@playwright/test';
import { promptBody } from '../src/prompts.ts';

const email = promptBody('Follow-up email', 'Write a {{tone}} follow-up to {{person}} about {{topic}}.\nKeep it {{tone}}.');
const plain = promptBody('Summarize', 'Summarize the text above in three bullets.');

async function openPrompts(page: Page) {
  const records = [
    { recordName: 'P1', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Prompts/Follow-up email.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: email },
    } },
    { recordName: 'P2', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Prompts/Summarize.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: plain },
    } },
    { recordName: 'N1', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Ideas.md' }, modified: { value: 900 }, pinned: { value: 0 }, body: { value: '# Ideas\n\nA plain note.' },
    } },
  ];
  await page.addInitScript(() => {
    const copies: string[] = [];
    (window as unknown as { copies: string[] }).copies = copies;
    Object.defineProperty(navigator, 'clipboard', { configurable: true, value: {
      writeText: async (text: string) => { copies.push(text); },
      readText: async () => copies.at(-1) ?? '',
    } });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Prompts: 'message-square' }, integrationFolders: ['Prompts'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') (window.saved ??= []).push(record);
          return { records: [{ ...record, recordChangeTag: 't2' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
}

test('a prompt lists its variables, fills them in, and copies with one tap', async ({ page }) => {
  await openPrompts(page);
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row', { hasText: 'Ideas' })).toBeVisible();
  await expect(page.locator('.note-row', { hasText: 'Follow-up email' })).toHaveCount(0);
  await expect(page.locator('.note-row', { hasText: 'Summarize' })).toHaveCount(0);

  await nav.getByRole('button', { name: 'Prompts', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const board = page.locator('.prompts');
  await expect(board.locator('.prompts-row')).toHaveCount(2);
  await expect(board.locator('.prompts-row').first()).toContainText('Follow-up email');
  await expect(board.getByLabel('Prompt title')).toHaveValue('Follow-up email');

  const fill = board.getByRole('complementary', { name: 'Fill in' });
  await expect(fill.locator('.prompts-field')).toHaveCount(3);
  await expect(fill.locator('.prompts-field span')).toHaveText(['tone', 'person', 'topic']);
  await fill.getByLabel('tone', { exact: true }).fill('friendly');
  await fill.getByLabel('person', { exact: true }).fill('Sam');
  await fill.getByLabel('topic', { exact: true }).fill('the launch');
  const filled = 'Write a friendly follow-up to Sam about the launch.\nKeep it friendly.';
  await expect(fill.getByLabel('Filled prompt')).toHaveText(filled);

  await fill.getByRole('button', { name: 'Copy' }).click();
  await expect(fill.getByRole('button', { name: 'Copied' })).toBeVisible();
  expect(await page.evaluate(() => (window as unknown as { copies: string[] }).copies)).toEqual([filled]);
  const history = await page.evaluate(() => JSON.parse(localStorage.getItem('dear.clipboard') ?? '{}') as { items?: { text: string }[] });
  expect(history.items?.[0]?.text).toBe(filled);

  await board.locator('.prompts-row', { hasText: 'Summarize' }).click();
  await expect(fill.locator('.prompts-field')).toHaveCount(0);
  await expect(fill.getByText(/No \{\{variables\}\} in this prompt/)).toBeVisible();

  await nav.getByRole('button', { name: 'Clipboard', exact: true }).click();
  await expect(page.locator('.clip-tile').first()).toContainText('Keep it friendly.');
});

test('a new prompt is saved as a note in the Prompts folder', async ({ page }) => {
  await openPrompts(page);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Prompts', exact: true }).click();
  const board = page.locator('.prompts');
  await board.getByRole('button', { name: 'New prompt' }).click();
  await expect(board.getByLabel('Prompt title')).toHaveValue('Untitled prompt');
  await board.getByLabel('Prompt title').fill('Standup');
  await board.getByLabel('Prompt', { exact: true }).fill('Yesterday {{done}}. Today {{next}}.');
  await expect(board.locator('.prompts-field span')).toHaveText(['done', 'next']);
  await board.getByRole('button', { name: 'Save prompt' }).click();
  await expect.poll(async () => page.evaluate(() => {
    const saved = (window as unknown as { saved?: { fields: { path: { value: string }; body: { value: string } } }[] }).saved ?? [];
    return saved.at(-1)?.fields.path.value;
  })).toBe('Prompts/Standup.md');
  const body = await page.evaluate(() => (window as unknown as { saved: { fields: { body: { value: string } } }[] }).saved.at(-1)!.fields.body.value);
  expect(body).toBe('# Standup\n\nYesterday {{done}}. Today {{next}}.');
});
