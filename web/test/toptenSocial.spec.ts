import { expect, test } from '@playwright/test';

const TOKEN = '11111111-2222-3333-4444-555555555555';

test('friend flow: landing, keyboard reorder, submit, reveal, copy grid, and Taste Match', async ({ page }) => {
  await page.route(`**/api/topten/challenge?t=${TOKEN}`, route =>
    route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        state: 'ready',
        title: 'Concerts',
        mode: 'rank_yours',
        ownerName: 'Jeff',
        itemCount: 3,
        items: ['Bjork', 'Radiohead', 'Robyn'],
      }),
    }),
  );

  let posted: { token: string; displayName: string; order: string[] } | null = null;
  await page.route('**/api/topten/respond', async route => {
    posted = route.request().postDataJSON();
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        state: 'ready',
        score: 100,
        ownerItems: ['Radiohead', 'Bjork', 'Robyn'],
        order: posted?.order ?? ['Radiohead', 'Bjork', 'Robyn'],
        mode: 'rank_yours',
        title: 'Concerts',
        ownerName: 'Jeff',
      }),
    });
  });

  await page.goto(`/?topten=${TOKEN}`);
  await expect(page.getByRole('heading', { name: 'TOP 10 CONCERTS' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Start' })).toBeDisabled();

  await page.getByLabel('Your name').fill('Sam');
  await expect(page.getByRole('button', { name: 'Start' })).toBeEnabled();
  await page.getByRole('button', { name: 'Start' }).click();

  // Keyboard / button reorder: move Radiohead up to #1
  await page.getByRole('button', { name: 'Move Radiohead up' }).click();
  const rows = page.locator('.topten-order-label');
  await expect(rows).toHaveText(['Radiohead', 'Bjork', 'Robyn']);

  await page.getByRole('button', { name: 'Lock it in' }).click();
  await expect(page.getByRole('heading', { name: /^100 out of 100\./ })).toHaveText('100/100');
  await expect(page.getByRole('img', { name: /Score 100 out of 100/ })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Copy grid' })).toBeVisible();
  await expect(page.getByRole('region', { name: /Taste Match 100%/ })).toBeVisible();
  expect(posted).toEqual({ token: TOKEN, displayName: 'Sam', order: ['Radiohead', 'Bjork', 'Robyn'] });
});

test('ended states: expired, revoked, full', async ({ page }) => {
  for (const [state, heading] of [
    ['expired', 'This Rank-Off expired'],
    ['revoked', 'This Rank-Off was ended'],
    ['full', 'This Rank-Off is full'],
  ] as const) {
    await page.route(`**/api/topten/challenge?t=${TOKEN}`, route =>
      route.fulfill({ status: 410, contentType: 'application/json', body: JSON.stringify({ state }) }),
    );
    await page.goto(`/?topten=${TOKEN}`);
    await expect(page.getByRole('heading', { name: heading })).toBeVisible();
  }
});
