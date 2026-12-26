import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';
import { load } from 'js-yaml';

type DearConfig = { dear: Record<string, string | number> };
const config = (load(readFileSync(new URL('../src/config.yaml', import.meta.url), 'utf8')) as DearConfig).dear;
const catalog = JSON.parse(readFileSync(new URL('../../shared/integrations.json', import.meta.url), 'utf8')) as {
  integrations: { id: string; name: string; platforms: string[] }[];
};

test('the home page introduces every client, sync, privacy, and the marketplace', async ({ page }) => {
  await page.goto('/');
  await expect(page.getByRole('heading', { level: 1 })).toHaveText(String(config.tagline));
  for (const tab of ['macOS', 'iOS', 'Web']) await expect(page.getByRole('tab', { name: tab })).toBeVisible();
  await page.getByRole('tab', { name: 'Web' }).click();
  await expect(page.getByRole('heading', { name: 'Any browser' })).toBeVisible();
  for (const id of ['features', 'sync', 'clients', 'privacy', 'integrations', 'faq']) await expect(page.locator(`#${id}`)).toHaveCount(1);
  await expect(page.locator('#privacy')).toContainText('Data Encrypted At Rest');
  await expect(page.locator('#sync')).toContainText(String(config.cloudKitContainer));
  await expect(page.getByRole('link', { name: 'Browse the marketplace' })).toHaveAttribute('href', String(config.marketplaceURL));
  await expect(page.getByRole('link', { name: 'Open Dear on the web' }).first()).toHaveAttribute('href', String(config.appURL));
});

test('the marketplace lists every shared integration with the right action', async ({ page }) => {
  await page.goto('/marketplace');
  await expect(page.getByRole('heading', { name: 'Integrations', level: 1 })).toBeVisible();
  const tiles = page.getByRole('list', { name: 'Integrations' }).locator('.market-tile');
  await expect(tiles).toHaveCount(catalog.integrations.length);
  for (const entry of catalog.integrations) {
    const tile = page.locator(`#${entry.id}`);
    if (entry.platforms.includes('Web')) {
      await expect(tile.getByRole('link', { name: `Add ${entry.name}` })).toHaveAttribute('href', `${config.appURL}/?add=${entry.id}`);
    } else {
      await expect(tile).toContainText(entry.platforms.includes('iPhone') ? 'Add it in the Mac or iPhone app.' : 'Add it in the Mac app.');
    }
  }
  await expect(page.getByRole('link', { name: 'Privacy Policy' }).first()).toHaveAttribute('href', /^https:\/\/dearnotes\.app\/privacy$/);
});

test('the switch page explains each export and opens the web import', async ({ page }) => {
  await page.goto('/switch');
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Bring every note with you');
  for (const app of ['Obsidian', 'Notion', 'Evernote', 'Mem', 'Apple Notes']) await expect(page.locator('#sources')).toContainText(app);
  await expect(page.getByRole('link', { name: 'Mem migration guide' })).toHaveAttribute('href', '/switch-from-mem');
  await expect(page.getByRole('link', { name: 'Import on the web' }).first()).toHaveAttribute('href', `${config.appURL}/?import=1`);
  await expect(page.locator('main')).not.toContainText('Bear');
  await page.goto('/');
  await expect(page.getByRole('link', { name: 'Switching from Obsidian, Notion, Evernote, or Mem?' })).toHaveAttribute('href', '/switch');
});

test('the Mem migration page explains export, import, and iCloud storage', async ({ page }) => {
  await page.goto('/switch-from-mem');
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Switch from Mem to Dear');
  await expect(page).toHaveTitle(/Switch from Mem to Dear/);
  await expect(page.locator('meta[name="description"]')).toHaveAttribute('content', /Mem shuts down on January 15, 2027/);
  await expect(page.locator('meta[property="og:title"]')).toHaveAttribute('content', /Switch from Mem to Dear/);
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute('href', 'https://dearnotes.app/switch-from-mem');
  await expect(page.locator('#export')).toContainText('Settings → Exports');
  await expect(page.locator('#export')).toContainText('My Computer');
  await expect(page.locator('#import')).toContainText('Import Notes');
  await expect(page.locator('#why')).toContainText('Data Encrypted At Rest');
  await expect(page.locator('#left-out')).toContainText('JSON');
  await expect(page.getByRole('link', { name: 'Import on the web' }).first()).toHaveAttribute('href', `${config.appURL}/?import=1`);
  await expect(page.locator('main')).not.toContainText('Bear');
  await page.goto('/');
  await expect(page.getByRole('link', { name: 'Switch from Mem' })).toHaveAttribute('href', '/switch-from-mem');
  await page.goto('/migrate/mem');
  await page.waitForURL(/\/switch-from-mem$/);
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Switch from Mem to Dear');
});

for (const [path, title, mustSay] of [
  ['/privacy', 'Privacy Policy', ['CloudKit', 'encrypted at rest', 'not end-to-end encrypted']],
  ['/terms', 'Terms of Use', ['Governing law', String(config.governingLaw)]],
  ['/data-retention', 'Data Retention Policy', ['Retention schedule', 'Shared notes']],
] as const) {
  test(`${title} names the publisher, the contact, and the facts it must state`, async ({ page }) => {
    await page.goto(path);
    await expect(page.getByRole('heading', { name: title, level: 1 })).toBeVisible();
    const article = page.locator('article');
    await expect(article).toContainText(String(config.publisher));
    await expect(article.getByRole('link', { name: String(config.contactEmail) }).first()).toHaveAttribute('href', `mailto:${config.contactEmail}`);
    for (const phrase of mustSay) await expect(article).toContainText(phrase, { ignoreCase: true });
    for (const link of await page.getByRole('navigation', { name: 'On this page' }).getByRole('link').all()) {
      const href = await link.getAttribute('href');
      if (href?.startsWith('#')) await expect(page.locator(href)).toHaveCount(1);
    }
  });
}

test('every internal link on every page resolves', async ({ page, request }) => {
  const seen = new Set<string>();
  const queue = ['/', '/switch', '/switch-from-mem', '/marketplace', '/privacy', '/terms', '/data-retention'];
  while (queue.length) {
    const path = queue.shift()!;
    if (seen.has(path)) continue;
    seen.add(path);
    const response = await request.get(path);
    expect(response.status(), path).toBe(200);
    if (!response.headers()['content-type']?.includes('text/html')) continue;
    await page.goto(path);
    const hrefs = await page.locator('a[href]').evaluateAll(links => links.map(link => link.getAttribute('href') ?? ''));
    for (const href of hrefs) {
      if (!href.startsWith('/') || href.startsWith('//')) continue;
      const clean = href.split('#')[0] || '/';
      if (!seen.has(clean)) queue.push(clean);
    }
  }
  expect(seen.size).toBeGreaterThanOrEqual(5);
});

test('the site sets no cookies', async ({ page, context }) => {
  for (const path of ['/', '/marketplace', '/privacy']) await page.goto(path);
  expect(await context.cookies()).toEqual([]);
});
