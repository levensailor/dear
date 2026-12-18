import { expect, test } from '@playwright/test';

const token = '0D3F5C2A-6B1E-4C7D-9A8B-1234567890AB';

test('a shared link waits for a click, then opens the note once', async ({ page }) => {
  let opens = 0;
  await page.route('**/api/share/open', async route => {
    opens++;
    expect(route.request().method()).toBe('POST');
    expect(route.request().postDataJSON()).toEqual({ token });
    await route.fulfill(opens === 1
      ? { status: 200, contentType: 'application/json', body: JSON.stringify({ state: 'ready', title: 'Groceries', body: '- Eggs\n- Bread' }) }
      : { status: 404, contentType: 'application/json', body: JSON.stringify({ state: 'missing' }) });
  });
  await page.goto(`/?share=${token}`);
  await expect(page.getByText('It opens once')).toBeVisible();
  expect(opens).toBe(0);
  await page.getByRole('button', { name: 'Open note' }).click();
  await expect(page.getByRole('heading', { name: 'Groceries' })).toBeVisible();
  await expect(page.locator('.share-body')).toHaveText('- Eggs\n- Bread');
  await page.reload();
  await page.getByRole('button', { name: 'Open note' }).click();
  await expect(page.getByText('This link was already opened, or it does not exist.')).toBeVisible();
});

test('an expired or unavailable link says so', async ({ page }) => {
  await page.route('**/api/share/open', route => route.fulfill({ status: 410, contentType: 'application/json', body: JSON.stringify({ state: 'expired' }) }));
  await page.goto(`/?share=${token}`);
  await page.getByRole('button', { name: 'Open note' }).click();
  await expect(page.getByText('This link expired.')).toBeVisible();
  await page.unroute('**/api/share/open');
  await page.route('**/api/share/open', route => route.fulfill({ status: 503, contentType: 'application/json', body: JSON.stringify({ state: 'unavailable' }) }));
  await page.reload();
  await page.getByRole('button', { name: 'Open note' }).click();
  await expect(page.getByText('Shared notes are unavailable right now.')).toBeVisible();
});
