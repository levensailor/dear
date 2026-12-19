import { expect, test, type Page } from '@playwright/test';

const body = '# Inspiration\n\n<!-- dear-inspiration {"version":1,"entities":[{"id":"a","kind":"bubble","theta":0.4,"phi":1.2,"scale":1,"title":"a line"}],"edges":[],"media":{}} -->\n';

async function openGlobe(page: Page) {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Inspiration: 'globe' }, integrationFolders: ['Inspiration'] }) } } };
    const notes = [{ recordName: 'I1', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Inspiration/Inspiration.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: ${JSON.stringify(body)} },
    } }];
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') window.created = record;
          return { records: [{ ...record, recordChangeTag: 't2' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Inspiration', exact: true }).click();
  const board = page.locator('.inspiration-board');
  await expect(board.locator('.insp-word')).toHaveText('Inspiration');
  return board;
}

const savedBody = (page: Page) => page.evaluate(() => (window as unknown as { created?: { fields: { body: { value: string } } } }).created?.fields.body.value ?? '');

test('a still click on the globe offers the plus there, and the plus adds a bubble at that spot', async ({ page }) => {
  const board = await openGlobe(page);
  const add = board.getByRole('button', { name: 'Add bubble' });
  await expect(add).toBeHidden();
  const box = (await board.boundingBox())!;
  const spot = { x: box.x + box.width / 2 + 40, y: box.y + box.height / 2 - 30 };
  await page.mouse.click(spot.x, spot.y);
  await expect(add).toBeVisible();
  const plus = (await add.boundingBox())!;
  expect(Math.abs(plus.x + plus.width / 2 - spot.x)).toBeLessThan(4);
  expect(Math.abs(plus.y + plus.height / 2 - spot.y)).toBeLessThan(4);

  await add.click();
  await expect(add).toBeHidden();
  await board.getByLabel('Bubble name').fill('second line');
  await expect.poll(() => savedBody(page)).toContain('second line');
  const saved = JSON.parse((await savedBody(page)).split('<!-- dear-inspiration ')[1].split(' -->')[0]) as { entities: { title: string; theta: number; phi: number }[] };
  const added = saved.entities.find(entity => entity.title === 'second line')!;
  // The camera starts facing +z, so a click just right of and above center lands near theta π/2, phi π/2.
  expect(added.theta).toBeGreaterThan(1.2);
  expect(added.theta).toBeLessThan(Math.PI / 2);
  expect(added.phi).toBeLessThan(Math.PI / 2);
  expect(added.phi).toBeGreaterThan(1.2);
});

test('spinning the globe or clicking off it offers no plus, and nothing sits at the bottom right', async ({ page }) => {
  const board = await openGlobe(page);
  const add = board.getByRole('button', { name: 'Add bubble' });
  const box = (await board.boundingBox())!;
  const middle = { x: box.x + box.width / 2, y: box.y + box.height / 2 };
  await page.mouse.move(middle.x, middle.y);
  await page.mouse.down();
  await page.mouse.move(middle.x + 80, middle.y + 10, { steps: 6 });
  await page.mouse.up();
  await expect(add).toBeHidden();

  await page.mouse.click(middle.x, middle.y);
  await expect(add).toBeVisible();
  await page.mouse.click(box.x + 12, box.y + box.height - 12);
  await expect(add).toBeHidden();

  await page.mouse.click(middle.x, middle.y);
  await expect(add).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(add).toBeHidden();
});

test('the plus key adds a bubble facing the viewer', async ({ page }) => {
  const board = await openGlobe(page);
  await board.click({ position: { x: 8, y: 8 } });
  await page.keyboard.press('+');
  await expect(board.getByLabel('Bubble name')).toBeVisible();
});
