import { expect, test, type Page } from '@playwright/test';

async function openBlank(page: Page) {
  await page.route('**/qa-persistence', route => route.fulfill({
    contentType: 'text/html',
    body: '<!DOCTYPE html><html lang="en"><head><title>Persistence test</title></head><body></body></html>',
  }));
  await page.goto('/qa-persistence');
}

async function cacheAction(page: Page, action: 'write' | 'read' | 'retain' | 'forget' | 'forget-all', container = 'qa-container', user = 'alice', token = 'first', complete = true) {
  return page.evaluate(async ({ action, container, user, token, complete }) => {
    const cachePath = '/src/noteCache.ts';
    const libraryPath = '/src/library.ts';
    const caches = await import(/* @vite-ignore */ cachePath) as typeof import('../src/noteCache.ts');
    const library = await import(/* @vite-ignore */ libraryPath) as typeof import('../src/library.ts');
    const cache = caches.browserLibraryCache();
    if (action === 'write') {
      const note = library.noteFromFields('N1', 'Personal/Private.md', `# Private\n\n${user} ${token}`, 1000, false, 'tag-1');
      await cache.write(container, user, { notes: new Map([[note.id, note]]), token, complete });
    } else if (action === 'retain') {
      await cache.retain(container, user);
    } else if (action === 'forget') {
      await cache.forget(container, user);
    } else if (action === 'forget-all') {
      await cache.forget(container);
    }
    const saved = await cache.read(container, user);
    return saved ? { token: saved.token, body: saved.notes.get('N1')?.body, changeTag: saved.notes.get('N1')?.changeTag } : null;
  }, { action, container, user, token, complete });
}

test('browser cache persists across reloads and keeps the last complete library', async ({ page }) => {
  await openBlank(page);
  expect(await cacheAction(page, 'read')).toBeNull();
  const first = await cacheAction(page, 'write');
  expect(first).toEqual({ token: 'first', body: '# Private\n\nalice first', changeTag: 'tag-1' });

  await page.reload();
  expect(await cacheAction(page, 'read')).toEqual(first);
  expect(await cacheAction(page, 'write', 'qa-container', 'alice', 'unfinished', false)).toEqual(first);

  const second = await cacheAction(page, 'write', 'qa-container', 'alice', 'second');
  expect(second?.token).toBe('second');
  await page.reload();
  expect(await cacheAction(page, 'read')).toEqual(second);
});

test('browser cache removes other accounts and deletes only the requested container', async ({ page }) => {
  await openBlank(page);
  await cacheAction(page, 'write', 'qa-container', 'alice');
  await cacheAction(page, 'write', 'qa-container', 'bob');
  await cacheAction(page, 'write', 'qa-container-other', 'alice');

  expect((await cacheAction(page, 'retain', 'qa-container', 'bob'))?.body).toContain('bob');
  await page.reload();
  expect(await cacheAction(page, 'read', 'qa-container', 'alice')).toBeNull();
  expect(await cacheAction(page, 'read', 'qa-container', 'bob')).not.toBeNull();

  expect(await cacheAction(page, 'forget', 'qa-container', 'bob')).toBeNull();
  await cacheAction(page, 'write', 'qa-container', 'alice');
  await cacheAction(page, 'write', 'qa-container', 'bob');
  expect(await cacheAction(page, 'forget-all', 'qa-container', 'alice')).toBeNull();

  await page.reload();
  expect(await cacheAction(page, 'read', 'qa-container', 'alice')).toBeNull();
  expect(await cacheAction(page, 'read', 'qa-container', 'bob')).toBeNull();
  expect(await cacheAction(page, 'read', 'qa-container-other', 'alice')).not.toBeNull();
});

test('browser cache ignores outdated or corrupted stored libraries', async ({ page }) => {
  await openBlank(page);
  for (const raw of ['{broken', JSON.stringify({ v: 4, token: 'old', notes: [] }), { unexpected: true }]) {
    await cacheAction(page, 'write');
    await page.evaluate(async value => {
      await new Promise<void>((resolve, reject) => {
        const open = indexedDB.open('dear-notes', 1);
        open.onerror = () => reject(open.error);
        open.onsuccess = () => {
          const db = open.result;
          const tx = db.transaction('libraries', 'readwrite');
          tx.objectStore('libraries').put(value, 'qa-container\0alice');
          tx.oncomplete = () => { db.close(); resolve(); };
          tx.onerror = () => { db.close(); reject(tx.error); };
        };
      });
    }, raw);
    await page.reload();
    expect(await cacheAction(page, 'read')).toBeNull();
  }
  expect((await cacheAction(page, 'write', 'qa-container', 'alice', 'rebuilt'))?.token).toBe('rebuilt');
});

test('unavailable browser storage does not reject cache operations', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(window, 'indexedDB', {
      configurable: true,
      value: { open() { throw new DOMException('Storage disabled', 'SecurityError'); } },
    });
  });
  await openBlank(page);
  expect(await cacheAction(page, 'write')).toBeNull();
  expect(await cacheAction(page, 'read')).toBeNull();
  expect(await cacheAction(page, 'retain')).toBeNull();
  expect(await cacheAction(page, 'forget')).toBeNull();
  expect(await cacheAction(page, 'forget-all')).toBeNull();
});

test('mobile design system controls support keyboard selection and persist after reload', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/?sample=1');
  const library = page.getByRole('button', { name: 'Library', exact: true });
  if (await library.isVisible()) await library.click();
  const appearance = page.locator('summary').filter({ hasText: 'Appearance' });
  await appearance.focus();
  await page.keyboard.press('Enter');
  const picker = page.getByLabel('Design System', { exact: true });
  await expect(picker).toBeVisible();
  await picker.selectOption('nike');
  await expect(page.locator('.shell')).toHaveAttribute('data-chrome', 'nike');
  await page.getByLabel('Font', { exact: true }).selectOption('Georgia');
  await picker.selectOption('liquid');
  await picker.selectOption('nike');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Georgia');
  await expect.poll(() => page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);

  await page.reload();
  await expect(page.locator('.shell')).toHaveAttribute('data-chrome', 'nike');
  if (await library.isVisible()) await library.click();
  if (!(await picker.isVisible())) {
    await appearance.focus();
    await page.keyboard.press('Enter');
  }
  await expect(picker).toHaveValue('nike');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Georgia');
});
