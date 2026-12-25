import { expect, test } from '@playwright/test';

const TOKEN = '11111111-2222-3333-4444-555555555555';
const RESP_ID = '22222222-3333-4444-5555-666666666666';
const VIEWER_KEY = 'b'.repeat(64);

test('friend flow: topic only, build own list, reorder, submit, see owner + other friends', async ({ page }) => {
  await page.route(`**/api/topten/challenge?t=${TOKEN}`, route =>
    route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        state: 'ready',
        title: 'Concerts',
        ownerName: 'Jeff',
        itemCount: 3,
        minItems: 3,
        maxItems: 10,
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
        responseId: RESP_ID,
        viewerKey: VIEWER_KEY,
        score: 100,
        ownerItems: ['Radiohead', 'Bjork', 'Robyn'],
        order: posted?.order ?? ['Radiohead', 'Bjork', 'Robyn'],
        title: 'Concerts',
        ownerName: 'Jeff',
        responses: [
          { id: RESP_ID, displayName: 'Sam', order: posted?.order ?? ['Radiohead', 'Bjork', 'Robyn'], score: 100, created: 2000 },
          { id: '33333333-4444-5555-6666-777777777777', displayName: 'Alex', order: ['Bjork', 'Frank Ocean', 'Robyn'], score: 60, created: 1000 },
        ],
      }),
    });
  });

  await page.goto(`/?topten=${TOKEN}`);
  await expect(page.getByRole('heading', { name: 'TOP 10 CONCERTS' })).toBeVisible();
  // Owner items must not be visible before submit
  await expect(page.getByText('Radiohead')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Start' })).toBeDisabled();

  await page.getByLabel('Your name').fill('Sam');
  await expect(page.getByRole('button', { name: 'Start' })).toBeEnabled();
  await page.getByRole('button', { name: 'Start' }).click();

  // Type own entries into slots 1-3
  await page.getByLabel('Rank 1', { exact: true }).fill('Bjork');
  await page.getByLabel('Rank 2').fill('Radiohead');
  await expect(page.getByRole('button', { name: 'Lock it in' })).toBeDisabled();
  await page.getByLabel('Rank 3').fill('Robyn');
  await expect(page.getByRole('button', { name: 'Lock it in' })).toBeEnabled();

  // Reorder slot 2 up to slot 1
  await page.getByRole('button', { name: 'Move slot 2 up' }).click();
  await expect(page.getByLabel('Rank 1', { exact: true })).toHaveValue('Radiohead');
  await expect(page.getByLabel('Rank 2')).toHaveValue('Bjork');

  await page.getByRole('button', { name: 'Lock it in' }).click();

  // Reveal shows Taste Match, side-by-side lists, and other submitted friend Alex
  await expect(page.getByRole('region', { name: /Taste Match 100%/ })).toBeVisible();
  await expect(page.getByRole('heading', { name: "JEFF'S LIST" })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'YOUR LIST' })).toBeVisible();
  await expect(page.getByText('Alex')).toBeVisible();
  await expect(page.getByText('Frank Ocean')).toBeVisible();
  expect(posted).toEqual({ token: TOKEN, displayName: 'Sam', order: ['Radiohead', 'Bjork', 'Robyn'] });

  // Reopening refreshes results with the viewer key returned at submit, sent as a header rather than in the URL
  let resultsRequest = null as { url: string; viewerKey: string | undefined } | null;
  await page.route(`**/api/topten/results?**`, async route => {
    resultsRequest = { url: route.request().url(), viewerKey: route.request().headers()['x-dear-viewer-key'] };
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        state: 'ready',
        responseId: RESP_ID,
        title: 'Concerts',
        ownerName: 'Jeff',
        ownerItems: ['Radiohead', 'Bjork', 'Robyn'],
        responses: [{ id: '44444444-5555-6666-7777-888888888888', displayName: 'Lee', order: ['Robyn', 'Bjork', 'Radiohead'], score: 40, created: 3000 }],
      }),
    });
  });
  await page.reload();
  await expect(page.getByText('Lee')).toBeVisible();
  expect(resultsRequest!.viewerKey).toBe(VIEWER_KEY);
  expect(resultsRequest!.url).not.toContain(VIEWER_KEY);
});

test('group list: add your own list, then see the Borda consensus and fun stats', async ({ page }) => {
  await page.route(`**/api/topten/challenge?t=${TOKEN}`, route =>
    route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({ state: 'ready', title: 'Concerts', ownerName: 'Jeff', mode: 'group', itemCount: 0, minItems: 3, maxItems: 10 }),
    }),
  );
  await page.route('**/api/topten/respond', route =>
    route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        state: 'ready',
        responseId: RESP_ID,
        score: 0,
        ownerItems: [],
        order: ['Radiohead', 'Bjork', 'Robyn'],
        title: 'Concerts',
        ownerName: 'Jeff',
        mode: 'group',
        responses: [
          { id: RESP_ID, displayName: 'Sam', order: ['Radiohead', 'Bjork', 'Robyn'], score: 0, created: 3000 },
          { id: '33333333-4444-5555-6666-777777777777', displayName: 'Alex', order: ['Bjork', 'Frank Ocean', 'Robyn'], score: 0, created: 1000 },
          { id: '44444444-5555-6666-7777-888888888888', displayName: 'Kim', order: ['Robyn', 'Radiohead', 'Daft Punk'], score: 0, created: 2000 },
        ],
      }),
    }),
  );

  await page.goto(`/?topten=${TOKEN}`);
  await expect(page.getByText('GROUP LIST', { exact: true })).toBeVisible();
  await expect(page.getByText(/started a group Top 10/)).toBeVisible();
  await page.getByLabel('Your name').fill('Sam');
  await page.getByRole('button', { name: 'Start' }).click();
  await page.getByLabel('Rank 1', { exact: true }).fill('Radiohead');
  await page.getByLabel('Rank 2').fill('Bjork');
  await page.getByLabel('Rank 3').fill('Robyn');
  await page.getByRole('button', { name: 'Lock it in' }).click();

  await expect(page.getByRole('heading', { name: 'Group Top 10' })).toBeVisible();
  const card = page.getByRole('region', { name: 'Group Top 10 from 3 lists' });
  await expect(card.locator('.topten-group-consensus li')).toHaveText([
    /Robyn.*26 pts · 3 lists/,
    /Bjork.*19 pts · 2 lists/,
    /Radiohead.*19 pts · 2 lists/,
    /Frank Ocean.*9 pts · 1 list/,
    /Daft Punk.*8 pts · 1 list/,
  ]);
  await expect(card).toContainText('Most controversial: Robyn: #1 for Kim, #3 for Alex');
  await expect(card).toContainText('Closest to the group:');
  await expect(card).toContainText('The outlier:');
  const lists = page.getByRole('region', { name: "Everyone's lists" });
  await expect(lists.getByText('Sam (you)')).toBeVisible();
  await expect(lists.getByText('Kim', { exact: true })).toBeVisible();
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
