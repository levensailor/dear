import { readFile } from 'node:fs/promises';
import { expect, test, type Page } from '@playwright/test';

async function fixture(page: Page, count = 2) {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const key = 'qa-cloud';
    let db = JSON.parse(localStorage.getItem(key) || 'null');
    if (!db) {
      db = { version: 1, records: {} };
      for (let i = 0; i < ${count}; i++) {
        const id = 'N' + i;
        db.records[id] = { recordName: id, recordType: 'Note', recordChangeTag: 't1', fields: {
          path: { value: (i % 2 ? 'Work/' : 'Personal/') + 'Note ' + i + '.md' },
          body: { value: '# Note ' + i + '\\n\\nOriginal body ' + i + '\\n\\n#' + (i % 2 ? 'work' : 'personal') },
          modified: { value: Date.now() - i * 1000 }
        } };
      }
    }
    const persist = () => localStorage.setItem(key, JSON.stringify(db));
    persist();
    window.qa = { db, readError: '', writeError: '' };
    let signedIn = !localStorage.getItem('qa-signed-out');
    const container = {
      setUpAuth: async () => signedIn ? { user: { recordName: 'qa-fixture' } } : null,
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(ids) {
          return { records: (Array.isArray(ids) ? ids : [ids]).map(id => db.records[id] || { recordName: id, serverErrorCode: 'NOT_FOUND' }) };
        },
        async saveRecords(input) {
          if (window.qa.writeError) throw { ckErrorCode: window.qa.writeError };
          const records = (Array.isArray(input) ? input : [input]).map(record => {
            const old = db.records[record.recordName];
            if (old?.recordChangeTag !== record.recordChangeTag) return { recordName: record.recordName, serverErrorCode: 'CONFLICT' };
            const saved = { ...record, fields: { ...(old?.fields || {}), ...record.fields }, recordChangeTag: 't' + (++db.version) };
            db.records[record.recordName] = saved;
            return saved;
          });
          persist();
          return { records };
        },
        async deleteRecords(input) {
          for (const r of input) delete db.records[r.recordName];
          persist();
          return { records: input };
        },
        async fetchRecordZoneChanges() {
          if (window.qa.readError) {
            const code = window.qa.readError;
            if (code === 'AUTHENTICATION_REQUIRED') { signedIn = false; localStorage.setItem('qa-signed-out', '1'); }
            throw { ckErrorCode: code };
          }
          return { zones: [{ syncToken: 's' + db.version, records: Object.values(db.records) }] };
        }
      }
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
}

type Saved = { recordName: string; recordType: string; fields: Record<string, { value: unknown }> };

async function savedNotes(page: Page): Promise<Saved[]> {
  return page.evaluate(() => (Object.values(JSON.parse(localStorage.getItem('qa-cloud') || '{"records":{}}').records) as Saved[]).filter(r => r.recordType === 'Note'));
}

async function fail(page: Page, kind: 'readError' | 'writeError', code: string) {
  await page.evaluate(({ kind, code }) => { (window as unknown as { qa: Record<string, string> }).qa[kind] = code; }, { kind, code });
}

async function openSource(page: Page) {
  await page.locator('.note-row', { hasText: 'Original body 0' }).click();
  await expect(page.getByRole('textbox', { name: 'Note title' })).toHaveValue('Note 0');
  await page.getByRole('button', { name: 'Show Markdown', exact: true }).click();
  return page.getByRole('textbox', { name: 'Markdown source' });
}

async function recordStatuses(page: Page) {
  await page.evaluate(() => {
    const messages: string[] = [];
    (window as unknown as { qaMessages: string[] }).qaMessages = messages;
    const collect = () => {
      for (const el of document.querySelectorAll('[role=status], [role=alert]')) {
        const text = el.textContent?.trim();
        if (text && messages.at(-1) !== text) messages.push(text);
      }
    };
    new MutationObserver(collect).observe(document.body, { subtree: true, childList: true, characterData: true });
    collect();
  });
}

const messages = (page: Page) => page.evaluate(() => (window as unknown as { qaMessages: string[] }).qaMessages);

test('failed saves keep the draft and a later edit saves the same note across reloads', async ({ page }) => {
  await fixture(page);
  const editor = await openSource(page);
  await recordStatuses(page);
  await fail(page, 'writeError', 'SERVICE_UNAVAILABLE');
  await editor.fill('\nDraft during outage');
  await expect.poll(() => messages(page)).toContain('Could not save to iCloud. Retrying when you edit again.');
  await expect(editor).toHaveValue('\nDraft during outage');
  expect((await savedNotes(page)).find(n => n.recordName === 'N0')!.fields.body.value).toContain('Original body 0');

  await fail(page, 'writeError', 'AUTHENTICATION_REQUIRED');
  await editor.fill('\nDraft after session expiry');
  await expect.poll(() => messages(page)).toContain('iCloud session expired. Download your edits, then reload to sign in again.');
  await expect(editor).toHaveValue('\nDraft after session expiry');

  await fail(page, 'writeError', '');
  await editor.fill('\nSaved after recovery');
  await expect.poll(async () => (await savedNotes(page)).find(n => n.recordName === 'N0')!.fields.body.value).toBe('# Note 0\n\nSaved after recovery');
  await page.reload();
  await page.locator('.note-row', { hasText: 'Saved after recovery' }).click();
  // The source view chosen before reloading is remembered.
  await expect(page.getByRole('textbox', { name: 'Markdown source' })).toHaveValue('\nSaved after recovery');
  expect((await savedNotes(page)).map(n => n.recordName).sort()).toEqual(['N0', 'N1']);
});

test('an expired session removes private notes and keeps them hidden after reload', async ({ page }) => {
  await fixture(page);
  const editor = await openSource(page);
  await expect(editor).toHaveValue(/Original body 0/);
  await fail(page, 'readError', 'AUTHENTICATION_REQUIRED');
  await page.getByRole('button', { name: 'Refresh', exact: true }).click();
  await expect(page.getByRole('dialog')).toBeVisible();
  await expect(page.getByText('Original body 0')).toHaveCount(0);
  await expect(page.getByText('Original body 1')).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole('dialog')).toBeVisible();
  await expect(page.getByText('Original body 0')).toHaveCount(0);
});

test('a failed refresh keeps the library and a later refresh recovers', async ({ page }) => {
  await fixture(page);
  await openSource(page);
  await recordStatuses(page);
  await fail(page, 'readError', 'SERVICE_UNAVAILABLE');
  await page.getByRole('button', { name: 'Refresh', exact: true }).click();
  await expect.poll(() => messages(page)).toContain('Could not complete iCloud sync. Try refreshing in a moment.');
  await expect(page.locator('.note-row')).toHaveCount(2);
  await fail(page, 'readError', '');
  // Sync resumes automatically after the backoff that follows a failed read.
  await expect(page.locator('main').getByRole('status').first()).toHaveText('Up to date with iCloud', { timeout: 20000 });
});

async function importFile(page: Page) {
  await page.getByRole('button', { name: 'Import notes' }).click();
  const chooser = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Choose files' }).click();
  await (await chooser).setFiles({ name: 'Imported.md', mimeType: 'text/markdown', buffer: Buffer.from('# Imported\n\nImported content 鹿\n') });
}

test('import, duplicate import, export, and trash preserve note identity', async ({ page }) => {
  await fixture(page);
  await expect(page.locator('.note-row')).toHaveCount(2);
  await importFile(page);
  await expect(page.locator('.note-row', { hasText: 'Imported' })).toHaveCount(1);
  const imported = (await savedNotes(page)).filter(n => String(n.fields.body?.value).includes('Imported content'));
  expect(imported).toHaveLength(1);

  await recordStatuses(page);
  await importFile(page);
  await expect.poll(async () => (await messages(page)).some(m => m.includes('1 already in Dear'))).toBe(true);
  expect(await savedNotes(page)).toHaveLength(3);

  await page.reload();
  await page.locator('.note-row', { hasText: 'Imported' }).click();
  const markdown = page.waitForEvent('download');
  await page.getByTitle('Download Markdown file').click();
  const md = await markdown;
  expect(md.suggestedFilename()).toBe('Imported.md');
  expect(await readFile((await md.path())!, 'utf8')).toBe('# Imported\n\nImported content 鹿\n');

  const html = page.waitForEvent('download');
  await page.getByTitle('Download a web page that loads nothing from the internet').click();
  const pageFile = await html;
  expect(await readFile((await pageFile.path())!, 'utf8')).toContain('Imported content 鹿');

  await page.locator('main').getByTitle('Move to Trash').click();
  await expect.poll(async () => String((await savedNotes(page)).find(n => n.recordName === imported[0].recordName)!.fields.path.value)).toMatch(/^_Trash\//);
  await page.reload();
  await expect(page.locator('.note-row')).toHaveCount(2);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^Trash/ }).click();
  await expect(page.locator('.note-row', { hasText: 'Imported' })).toHaveCount(1);
  expect(await savedNotes(page)).toHaveLength(3);
});

test('folders, tags, and search filter a thousand-note library', async ({ page }) => {
  await fixture(page, 1000);
  await expect(page.getByText('1000 notes', { exact: true })).toBeVisible({ timeout: 15000 });
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Work', exact: true }).click();
  await expect(page.getByText('500 notes', { exact: true })).toBeVisible();
  await nav.getByRole('button', { name: 'personal', exact: true }).click();
  await expect(page.getByText('500 notes', { exact: true })).toBeVisible();
  await expect(page.locator('.note-row').first()).toContainText('Original body 0');
  await nav.getByRole('button', { name: /^All notes/ }).click();

  const search = page.getByRole('searchbox', { name: 'Search notes' });
  await search.fill('Original body 999');
  await expect(page.locator('.note-row')).toHaveCount(1);
  await expect(page.locator('.note-row')).toContainText('Note 999');
  await search.fill('no-such-note-content');
  await expect(page.locator('.note-row')).toHaveCount(0);
  await search.fill('');
  await expect(page.getByText('1000 notes', { exact: true })).toBeVisible();
  expect(await page.locator('.note-row').count()).toBeLessThan(100);

  await page.setViewportSize({ width: 390, height: 844 });
  await expect.poll(() => page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
});

test('workspace controls have accessible names and the import dialog supports keyboard dismissal', async ({ page }) => {
  await fixture(page);
  await openSource(page);
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Accessibility.enable');
  const unnamed = async () => {
    const tree = await cdp.send('Accessibility.getFullAXTree');
    const roles = ['button', 'link', 'textbox', 'searchbox', 'checkbox', 'combobox', 'slider', 'radio', 'tab', 'menuitem', 'switch'];
    return tree.nodes.filter(n => !n.ignored && roles.includes(String(n.role?.value)) && !String(n.name?.value || '').trim()).map(n => String(n.role?.value));
  };
  expect(await unnamed()).toEqual([]);
  await expect(page.locator('html')).toHaveAttribute('lang', /.+/);

  const importer = page.getByRole('button', { name: 'Import notes' });
  await importer.focus();
  await page.keyboard.press('Enter');
  const dialog = page.getByRole('dialog', { name: 'Import notes' });
  await expect(dialog).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Choose files' })).toBeFocused();
  expect(await unnamed()).toEqual([]);
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
  expect(await savedNotes(page)).toHaveLength(2);
});
