import { expect, test } from '@playwright/test';

test('sign-in becomes clickable when Apple is ready and notes open without waiting for appearance', async ({ page }) => {
  let releaseSDK!: () => void;
  const sdkReady = new Promise<void>(resolve => { releaseSDK = resolve; });
  await page.route('https://cdn.apple-cloudkit.com/**', async route => {
    await sdkReady;
    await route.fulfill({ contentType: 'text/javascript', body: `
      let signIn;
      const identity = { userRecordName: 'startup-fixture' };
      const sessionKey = 'dear-test-signed-in';
      const record = { recordName: 'N1', recordType: 'Note', recordChangeTag: 'r1', fields: {
        path: { value: 'Notes/First note.md' }, body: { value: '# First note\\n\\nReady to read.' }, modified: { value: 1000 }
      } };
      const container = {
        async setUpAuth() {
          if (sessionStorage.getItem(sessionKey)) return identity;
          const mount = document.getElementById('apple-sign-in-button');
          const button = mount.firstElementChild ?? mount.appendChild(document.createElement('div'));
          button.className = 'apple-auth-button';
          button.onclick = () => { sessionStorage.setItem(sessionKey, 'true'); signIn(identity); };
          return null;
        },
        whenUserSignsIn: () => new Promise(resolve => { signIn = resolve; }),
        whenUserSignsOut: () => new Promise(() => {}),
        privateCloudDatabase: {
          fetchRecords: id => id === 'Dear-Appearance-v1'
            ? new Promise(() => {})
            : Promise.resolve({ records: id.includes('N1') ? [record] : [{ serverErrorCode: 'NOT_FOUND' }] }),
          fetchRecordZoneChanges: async ([{ syncToken }]) => ({ zones: [{ records: syncToken ? [] : [record], syncToken: 's1' }] }),
        },
      };
      window.CloudKit = { configure() {}, getDefaultContainer: () => container };
    ` });
  });
  await page.goto('/', { waitUntil: 'domcontentloaded' });
  const apple = page.getByRole('button', { name: 'Sign In with Apple' });
  try {
    await expect(apple).toBeDisabled();
    await expect(page.getByRole('dialog').getByRole('status')).toHaveText('Connecting to iCloud...');
  } finally { releaseSDK(); }
  await expect(apple).toBeEnabled();
  await apple.click();
  const openNote = async () => {
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await page.getByRole('button', { name: /First note/ }).click();
    await expect(page.getByRole('textbox', { name: 'Rendered note' }).getByText('Ready to read.')).toBeVisible();
  };
  await openNote();
  await page.reload();
  await openNote();
});

test('a CloudKit script failure offers a working retry', async ({ page }) => {
  let requests = 0;
  await page.route('https://cdn.apple-cloudkit.com/**', route => {
    requests++;
    return route.abort();
  });
  await page.goto('/');
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByText('Unable to load CloudKit. Reload to try again.')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Sign In with Apple' })).toBeDisabled();
  await dialog.getByRole('button', { name: 'Retry' }).click();
  await expect.poll(() => requests).toBe(2);
});
