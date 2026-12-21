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
      publicCloudDatabase: {
        saveRecords: async record => {
          (window.tickets ||= []).push(record);
          return { records: [{ ...record, recordChangeTag: 'p1' }] };
        },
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

type Saved = { entities: { id: string; title: string; imageId?: string }[]; media: Record<string, string> };
const savedBoard = async (page: Page): Promise<Saved> => {
  const marked = (await savedBody(page)).split('<!-- dear-inspiration ')[1];
  return marked ? JSON.parse(marked.split(' -->')[0]) as Saved : { entities: [], media: {} };
};

/** Pastes a red picture as a file, the way a browser does after copying an image. */
async function pastePicture(page: Page, name: string) {
  await page.evaluate(async fileName => {
    const canvas = document.createElement('canvas');
    canvas.width = 900; canvas.height = 600;
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#c0362c';
    ctx.fillRect(0, 0, 900, 600);
    const blob = await new Promise<Blob>(resolve => canvas.toBlob(made => resolve(made!), 'image/png'));
    const data = new DataTransfer();
    data.items.add(new File([blob], fileName, { type: 'image/png' }));
    document.body.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
  }, name);
}

test('pasting an image makes a bubble named by image analysis, after a signed-in ticket', async ({ page }) => {
  const sent: { ticket: string; image: string; hints: Record<string, string> }[] = [];
  await page.route('**/api/inspiration/describe', async route => {
    sent.push(route.request().postDataJSON());
    await route.fulfill({ json: { state: 'named', title: 'Red Square' } });
  });
  const board = await openGlobe(page);
  await pastePicture(page, 'golden-gate.png');
  await expect.poll(async () => (await savedBoard(page)).entities.map(entity => entity.title)).toContain('Red Square');
  const saved = await savedBoard(page);
  const bubble = saved.entities.find(entity => entity.title === 'Red Square')!;
  expect(Object.keys(saved.media)).toEqual([bubble.imageId]);
  expect(saved.media[bubble.imageId!]).toMatch(/^data:image\/jpeg;base64,/);
  expect(saved.media[bubble.imageId!].length).toBeLessThan(160000);

  const tickets = await page.evaluate(() => (window as unknown as { tickets: { recordType: string; recordName: string; fields: { note: { value: string }; expires: { value: number } } }[] }).tickets);
  expect(tickets).toHaveLength(1);
  expect(tickets[0].recordType).toBe('DearShare');
  expect(tickets[0].fields.note.value).toBe('inspiration-describe');
  expect(tickets[0].fields.expires.value - Date.now()).toBeLessThan(3 * 60 * 1000);
  expect(sent).toHaveLength(1);
  expect(sent[0].ticket).toBe(tickets[0].recordName);
  expect(sent[0].image).toMatch(/^data:image\/jpeg;base64,/);
  expect(sent[0].hints).toEqual({ name: 'golden-gate.png' });
  await expect(board.locator('.insp-title', { hasText: 'Red Square' })).toBeVisible();
});

test('a pasted image keeps the name from its file when analysis is unavailable', async ({ page }) => {
  await page.route('**/api/inspiration/describe', route => route.fulfill({ status: 503, json: { state: 'unavailable' } }));
  await openGlobe(page);
  await pastePicture(page, 'golden-gate.png');
  await expect.poll(async () => (await savedBoard(page)).entities.map(entity => entity.title)).toContain('Golden gate');
});

test('a pasted web image is fetched and named from its alt text', async ({ page }) => {
  await page.route('**/api/inspiration/describe', route => route.fulfill({ json: { state: 'unnamed', title: '' } }));
  const png = await (async () => {
    await page.goto('about:blank');
    return page.evaluate(async () => {
      const canvas = document.createElement('canvas');
      canvas.width = 40; canvas.height = 40;
      canvas.getContext('2d')!.fillRect(0, 0, 40, 40);
      return canvas.toDataURL('image/png').split(',')[1];
    });
  })();
  await page.route('https://images.example.com/**', route => route.fulfill({ contentType: 'image/png', headers: { 'Access-Control-Allow-Origin': '*' }, body: Buffer.from(png, 'base64') }));
  await openGlobe(page);
  await page.evaluate(() => {
    const data = new DataTransfer();
    data.setData('text/html', '<meta charset="utf-8"><img src="https://images.example.com/aurora.png" alt="Northern Lights over Tromsø">');
    document.body.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
  });
  await expect.poll(async () => (await savedBoard(page)).entities.map(entity => entity.title)).toContain('Northern Lights');
});

test('choosing a new image for a bubble replaces the old one instead of keeping both', async ({ page }) => {
  const board = await openGlobe(page);
  const png = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 1200; canvas.height = 800;
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#2c6bc0';
    ctx.fillRect(0, 0, 1200, 800);
    return canvas.toDataURL('image/png').split(',')[1];
  });
  await board.click({ position: { x: 8, y: 8 } });
  await page.keyboard.press('+');
  await board.getByLabel('Bubble name').fill('sea');
  const file = { name: 'sea.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') };
  await board.getByLabel('Bubble image').setInputFiles(file);
  await expect.poll(async () => Object.keys((await savedBoard(page)).media).length).toBe(1);
  await board.getByLabel('Bubble image').setInputFiles(file);
  await expect.poll(async () => {
    const saved = await savedBoard(page);
    const sea = saved.entities.find(entity => entity.title === 'sea');
    return sea?.imageId && Object.keys(saved.media).length === 1 && saved.media[sea.imageId] ? 'one' : 'more';
  }).toBe('one');
});

test('bubble titles keep three to fifteen characters of whole words', async ({ page }) => {
  await openGlobe(page);
  const titles = await page.evaluate(() => {
    const globe = (window as unknown as { DearInspiration: { title: (raw: string) => string; hintTitle: (hints: Record<string, string>) => string } }).DearInspiration;
    return [
      globe.title('golden_gate bridge at dusk'),
      globe.title('Supercalifragilistic'),
      globe.title('ok'),
      globe.title("  'Café Noir.' "),
      globe.hintTitle({ name: 'IMG_4821.HEIC' }),
      globe.hintTitle({ name: 'Screenshot 2026-12-18 at 9.41.03 AM.png' }),
      globe.hintTitle({ name: 'image.png', url: 'https://cdn.example.com/photos/cherry-blossoms.jpg' }),
      globe.hintTitle({ alt: '', title: 'Desert road', name: 'a1b2c3d4.jpg' }),
    ];
  });
  expect(titles).toEqual(['Golden gate', 'Supercalifragil', '', 'Café Noir', '', '', 'Cherry blossoms', 'Desert road']);
});

test('the trash button next to Add image removes the bubble and its picture', async ({ page }) => {
  const board = await openGlobe(page);
  const png = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 300; canvas.height = 300;
    canvas.getContext('2d')!.fillRect(0, 0, 300, 300);
    return canvas.toDataURL('image/png').split(',')[1];
  });
  await board.click({ position: { x: 8, y: 8 } });
  await page.keyboard.press('+');
  await board.getByLabel('Bubble name').fill('gone soon');
  await board.getByLabel('Bubble image').setInputFiles({ name: 'dot.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') });
  await expect.poll(async () => Object.keys((await savedBoard(page)).media).length).toBe(1);

  const trash = board.getByRole('button', { name: 'Remove bubble' });
  const add = (await board.locator('.insp-file').boundingBox())!;
  const bin = (await trash.boundingBox())!;
  expect(Math.abs(bin.y + bin.height / 2 - (add.y + add.height / 2))).toBeLessThan(4);
  expect(bin.x).toBeGreaterThan(add.x + add.width);

  await trash.click();
  await expect(board.getByLabel('Bubble name')).toHaveCount(0);
  await expect.poll(async () => {
    const saved = await savedBoard(page);
    return { titles: saved.entities.map(entity => entity.title), media: Object.keys(saved.media).length };
  }).toEqual({ titles: ['a line'], media: 0 });
});

test('the globe sits on the app pane in the theme colors, not a black stage', async ({ page }) => {
  const board = await openGlobe(page);
  const look = await board.evaluate(node => {
    const stage = node.querySelector('.insp-stage') ?? node;
    const canvas = node.querySelector('canvas')!;
    const shell = getComputedStyle(document.querySelector('.shell')!);
    const probe = document.createElement('span');
    document.querySelector('.shell')!.appendChild(probe);
    probe.style.color = shell.getPropertyValue('--dear-text');
    const ink = getComputedStyle(probe).color;
    probe.remove();
    return { board: getComputedStyle(node).backgroundColor, stage: getComputedStyle(stage).backgroundColor, canvas: getComputedStyle(canvas).backgroundColor, ink, word: getComputedStyle(node.querySelector('.insp-word')!).color };
  });
  expect(look.board).toBe('rgba(0, 0, 0, 0)');
  expect(look.stage).toBe('rgba(0, 0, 0, 0)');
  expect(look.canvas).toBe('rgba(0, 0, 0, 0)');
  await board.click({ position: { x: 8, y: 8 } });
  await page.keyboard.press('+');
  const card = await board.locator('.insp-card').evaluate(node => ({ color: getComputedStyle(node).color, background: getComputedStyle(node).backgroundColor }));
  expect(card.color).toBe(look.ink);
  const lightness = (card.background.match(/[\d.]+/g) ?? []).slice(0, 3).map(Number);
  const max = card.background.startsWith('color(') ? 1 : 255;
  expect(lightness.every(value => value / max > 0.8)).toBe(true);
});
