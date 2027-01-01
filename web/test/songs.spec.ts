import { expect, test, type Page } from '@playwright/test';
import { songBody, songTitleSize } from '../src/songs.ts';

const titles = ['Halo', 'Pete Davidson', 'The Ballad of the Very Long Song Name That Keeps Going'];

async function openSongs(page: Page) {
  const records = titles.map((title, sort) => ({
    recordName: `S${sort}`, recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: `Songs/${title}.md` }, modified: { value: 1000 + sort }, pinned: { value: 0 },
      body: { value: songBody(title, 'verse', { startsOn: '', hidden: false, sort, tabs: { version: 1, pages: [] } }) },
    },
  }));
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Songs: 'music' }, integrationFolders: ['Songs'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => ({ records: [{ ...record, recordChangeTag: 't2' }] }),
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Songs', exact: true }).click();
  await expect(page.locator('.songs-row')).toHaveCount(titles.length);
}

test('a song name fills the width of its row without changing the row', async ({ page }) => {
  await openSongs(page);
  const rows = page.locator('.songs-row');
  const measured = await rows.evaluateAll(buttons => buttons.map(button => {
    const title = button.querySelector<HTMLElement>('.songs-row-title')!;
    const box = button.getBoundingClientRect();
    const text = document.createRange();
    text.selectNodeContents(title);
    return {
      height: box.height,
      width: box.width,
      size: parseFloat(getComputedStyle(title).fontSize),
      align: getComputedStyle(title).textAlign,
      fits: text.getBoundingClientRect().width <= title.getBoundingClientRect().width,
      lineHeight: title.getBoundingClientRect().height,
    };
  }));
  const [short, medium, long] = measured;
  expect(short.size).toBe(songTitleSize.max);
  expect(medium.size).toBeLessThanOrEqual(songTitleSize.max);
  expect(long.size).toBeLessThan(medium.size);
  expect(long.size).toBeGreaterThanOrEqual(songTitleSize.min);
  expect(short.fits && medium.fits).toBe(true);
  expect(measured.every(row => row.align === 'left')).toBe(true);
  for (const row of measured) {
    expect(row.height).toBeCloseTo(30, 0);
    expect(row.width).toBeCloseTo(186, 0);
    expect(row.lineHeight).toBeLessThanOrEqual(row.height);
  }
});

test('song names use the same slight corner radius as the rest of the app, with the number in the top right', async ({ page }) => {
  await openSongs(page);
  await expect(page.locator('.songs-handle')).toHaveCount(0);
  await expect(page.locator('.songs-row').first()).toHaveCSS('border-radius', '8px');
  const placed = await page.locator('.songs-row').evaluateAll(rows => rows.map(row => {
    const box = row.getBoundingClientRect();
    const number = row.querySelector<HTMLElement>('.songs-row-index')!;
    const mark = number.getBoundingClientRect();
    return {
      text: number.textContent,
      top: mark.top - box.top,
      right: box.right - mark.right,
    };
  }));
  expect(placed.map(row => row.text)).toEqual(['1', '2', '3']);
  for (const row of placed) {
    expect(row.top).toBeGreaterThanOrEqual(0);
    expect(row.top).toBeLessThan(8);
    expect(row.right).toBeGreaterThanOrEqual(4);
    expect(row.right).toBeLessThan(12);
  }
});
