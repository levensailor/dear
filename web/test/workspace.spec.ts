import { expect, test } from '@playwright/test';

test('sample workspace supports mobile navigation, Markdown, and search', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/');
  await page.getByRole('button', { name: 'Explore a sample library' }).click();
  await expect(page.getByRole('heading', { name: 'Field Notes' })).toBeVisible();
  await page.getByRole('button', { name: 'Markdown source' }).click();
  await page.getByRole('textbox', { name: 'Markdown source' }).fill('# In this tab only\n\n![remote](https://example.com/tracker.png)\n\n<button>raw</button>');
  await page.getByRole('button', { name: 'Render Markdown' }).click();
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
      privateCloudDatabase: { async fetchRecordZoneChanges([options]) {
        if (options.syncToken) return { zones: [{ records: [], syncToken: 'next' }] };
        return { zones: [{ syncToken: 'initial', records: [{ recordName: 'OLD', recordType: 'Note', fields: {
          path: { value: 'Archive/Older.md' }, body: { value: '# Older private note' }, modified: { value: 1000 }
        } }] }] };
      } },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('button', { name: /Older private note/ }).click();
  await expect(page.getByRole('heading', { name: 'Older private note' })).toBeVisible();
  await page.getByRole('button', { name: 'Markdown source' }).click();
  await expect(page.getByRole('textbox', { name: 'Markdown source' })).not.toBeEditable();
  await page.getByRole('button', { name: 'Fixture sign out' }).click();
  await expect(page.getByText('Older private note')).toHaveCount(0);
  await expect(page.getByRole('status')).toContainText('Sign in with the Apple Account');
});
