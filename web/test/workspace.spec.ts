import { expect, test } from '@playwright/test';

test('sample workspace supports mobile navigation, Markdown, and search', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/');
  await expect(page.locator('.brand img')).toBeVisible();
  await page.getByRole('button', { name: 'Explore a sample library' }).click();
  await expect(page.getByRole('heading', { name: 'Field Notes' })).toBeVisible();
  const task = page.getByRole('checkbox', { name: 'Task' }).nth(1);
  await task.click();
  await expect(task).toBeChecked();
  await page.getByRole('button', { name: 'Edit', exact: true }).click();
  const editor = page.getByRole('textbox', { name: 'Markdown source' });
  await editor.fill('# In this tab only\n\n![remote](https://example.com/tracker.png)\n\n<button>raw</button>\n\nword');
  await editor.evaluate(element => { const input = element as HTMLTextAreaElement; input.setSelectionRange(input.value.length, input.value.length); });
  await page.getByRole('button', { name: 'Bold', exact: true }).click();
  await expect(editor).toHaveValue(/\*\*word\*\*$/);
  await expect(page.locator('link[rel=icon]')).toHaveAttribute('href', '/deer.svg');
  await page.getByRole('button', { name: 'Done', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'In this tab only' })).toBeVisible();
  await expect(page.getByText('[Image: remote]')).toBeVisible();
  await expect(page.getByRole('button', { name: 'raw', exact: true })).toHaveCount(0);
  await page.getByRole('button', { name: 'Library', exact: true }).click();
  const navigation = page.getByRole('navigation', { name: 'Note collections' });
  for (const label of ['All notes', 'Pinned', 'To do', 'Trash', 'Personal', 'books']) {
    await expect(navigation.getByRole('button', { name: label, exact: true }).locator('svg')).toBeVisible();
  }
  await expect(page.getByRole('button', { name: /Pinned: Field Notes/ }).locator('svg')).toBeVisible();
  await page.getByRole('searchbox').fill('peregrine');
  await expect(page.getByRole('button', { name: /Reading List/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /Field Notes/ })).toHaveCount(0);
});

test('CloudKit session reads a historical note and clears it on sign-out', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    let signOut;
    let identity = { user: { recordName: 'fixture' } };
    const container = {
      async setUpAuth() {
        const button = document.createElement('button');
        button.textContent = 'Fixture sign out';
        button.onclick = () => { identity = null; button.remove(); signOut(); };
        if (identity) document.getElementById('apple-sign-out-button').append(button);
        return identity;
      },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(resolve => { signOut = resolve; }),
      privateCloudDatabase: { async fetchRecords(id) {
        if (id !== 'Dear-Appearance-v1') throw Error('Unexpected record');
        return { records: [appearance] };
      }, async saveRecords(record, options) {
        if (record.recordType === 'Note' && !record.recordChangeTag) {
          window.created = record;
          return { records: [{ ...record, recordChangeTag: 'c1' }] };
        }
        if (record.recordType === 'Note') {
          if (options?.zoneID?.zoneName !== 'Notes' || !['n1', 'c1'].includes(record.recordChangeTag)) return { records: [{ recordName: record.recordName, serverErrorCode: 'CONFLICT' }] };
          window.savedNote = record.fields.body.value;
          return { records: [{ ...record, recordChangeTag: 'n2' }] };
        }
        if (record.recordChangeTag !== appearance.recordChangeTag) throw Error('Missing change tag');
        appearance = { ...record, recordChangeTag: 'second' }; return { records: [appearance] };
      }, async fetchRecordZoneChanges([options]) {
        if (options.syncToken) return { zones: [{ records: [], syncToken: 'next' }] };
        return { zones: [{ syncToken: 'initial', records: [{ recordName: 'OLD', recordType: 'Note', recordChangeTag: 'n1', fields: {
          path: { value: 'Archive/Older.md' }, body: { value: '# Older private note' }, modified: { value: 1000 }
        } }] }] };
      } },
    };
    let appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'first', fields: { payload: { value:
      JSON.stringify({themeID:'nord',customThemes:[],fontName:'Serif',fontSize:20,lineSpacing:6}) } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('button', { name: /Older private note/ }).click();
  await expect(page.getByRole('heading', { name: 'Older private note' })).toBeVisible();
  await page.getByRole('button', { name: 'Edit', exact: true }).click();
  const editor = page.getByRole('textbox', { name: 'Markdown source' });
  await editor.fill('# Older private note\n\nEdited on the web');
  await expect(page.getByText('Unsaved changes.', { exact: false })).toBeVisible();
  await page.keyboard.press('ControlOrMeta+s');
  await expect(page.locator('header > small[role=status]')).toContainText('Saved to iCloud');
  expect(await page.evaluate(() => (window as unknown as { savedNote: string }).savedNote)).toContain('Edited on the web');
  await expect(page.getByRole('button', { name: 'Save', exact: true })).toBeDisabled();
  await page.getByRole('button', { name: 'New note' }).click();
  await expect(editor).toBeFocused();
  const created = await page.evaluate(() => (window as unknown as { created: { recordName: string; fields: { path: { value: string } } } }).created);
  expect(created.fields.path.value).toBe('Untitled.md');
  expect(created.recordName).toMatch(/^[0-9A-F-]{36}$/);
  await editor.fill('# Written on the web');
  await page.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(page.locator('header > small[role=status]')).toContainText('Saved to iCloud');
  await expect(page.getByRole('button', { name: /Written on the web/ })).toBeVisible();
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await expect(page.getByLabel('Theme', { exact: true })).toHaveValue('nord');
  await page.getByLabel('Theme', { exact: true }).selectOption('forest');
  await expect(page.getByRole('status', { name: 'Appearance sync' })).toContainText('Appearance synced with iCloud');
  await expect(page.locator('.shell')).toHaveCSS('background-color', 'rgb(27, 36, 30)');
  await page.getByRole('button', { name: 'Fixture sign out' }).click();
  await expect(page.getByText('Older private note')).toHaveCount(0);
  await expect(page.locator('header > small[role=status]')).toContainText('Sign in with the Apple Account');
});
