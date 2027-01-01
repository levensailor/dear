import { readFile } from 'node:fs/promises';
import { expect, test, type Page } from '@playwright/test';
import { exportRect, exportScale, pdfScale, pngScale } from '../src/mindmap/export.ts';
import { layoutMap, mapBody, mapNoteID, palette, seedNodes, starterNodes } from '../src/mindmap/model.ts';

type Saved = { recordName: string; recordType?: string; fields: Record<string, { value: unknown }> };

const mapName = 'Plans';

type ExtraMap = { id: string; path: string; body: string };

async function mockCloud(page: Page, withMap: boolean, extra: ExtraMap[] = []) {
  const mapID = await mapNoteID(mapName);
  const nodes = withMap ? await seedNodes(mapID, 1000) : [];
  const body = mapBody({ name: mapName, version: 1 });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const mapID = ${JSON.stringify(mapID)};
    let version = 1;
    const changed = new Set();
    const records = {};
    for (const map of ${JSON.stringify(extra)}) {
      records[map.id] = { recordName: map.id, recordType: 'Note', recordChangeTag: 'x1', fields: {
        path: { value: map.path }, body: { value: map.body }, modified: { value: 1000 }, pinned: { value: 0 } } };
    }
    if (${withMap}) {
      records[mapID] = { recordName: mapID, recordType: 'Note', recordChangeTag: 't1', fields: {
        path: { value: ${JSON.stringify(`${mapName}/Mind Map.md`)} }, body: { value: ${JSON.stringify(body)} }, modified: { value: 1000 }, pinned: { value: 0 } } };
      for (const node of ${JSON.stringify(nodes)}) {
        records[node.id] = { recordName: node.id, recordType: 'MindMapNode', recordChangeTag: 'n1', fields: {
          board: { value: { recordName: mapID } }, parent: { value: node.parent }, rank: { value: node.rank }, title: { value: node.title },
          collapsed: { value: 0 }, color: { value: '' }, rev: { value: 1 }, trashed: { value: 0 }, modified: { value: 1000 } } };
      }
    }
    window.saves = [];
    function save(record) {
      const existing = records[record.recordName];
      if (!record.recordChangeTag && existing) return { recordName: record.recordName, serverErrorCode: 'EXISTS' };
      if (record.recordChangeTag && existing?.recordChangeTag !== record.recordChangeTag) return { recordName: record.recordName, serverErrorCode: 'CONFLICT' };
      const stored = { ...existing, ...record, fields: { ...(existing?.fields ?? {}), ...record.fields }, recordChangeTag: 't' + (++version) };
      records[record.recordName] = stored;
      changed.add(record.recordName);
      window.saves.push(record);
      return stored;
    }
    const database = {
      async fetchRecords(ids) {
        const list = Array.isArray(ids) ? ids : [ids];
        return { records: list.map(id => records[id] ?? { recordName: id, serverErrorCode: 'NOT_FOUND' }) };
      },
      async saveRecords(input) {
        return { records: (Array.isArray(input) ? input : [input]).map(save) };
      },
      async deleteRecords(list) { for (const item of list) delete records[item.recordName]; return { records: list }; },
      async fetchRecordZoneChanges([options]) {
        const list = Object.values(records).filter(record => !options.syncToken || changed.has(record.recordName))
          .filter(record => options.desiredRecordTypes.includes(record.recordType));
        changed.clear();
        return { zones: [{ syncToken: 's' + version, records: list }] };
      },
    };
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: database,
      publicCloudDatabase: database,
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
}

async function openMap(page: Page, extra: ExtraMap[] = []) {
  await mockCloud(page, true, extra);
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: new RegExp(`^${mapName}`) }).first().click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
}

const saves = (page: Page) => page.evaluate(() => (window as unknown as { saves: Saved[] }).saves);
const selectedText = (page: Page) => page.evaluate(() => document.getSelection()?.toString() ?? '');
const viewport = (page: Page) => page.locator('.react-flow__viewport').getAttribute('style');

test('the starter map draws the central topic, every branch, and a color per main branch', async ({ page }) => {
  await openMap(page);
  await expect(page.locator('.mindmap-root')).toHaveText(mapName);
  await expect(page.locator('.react-flow__edge')).toHaveCount(starterNodes.length);
  const mains = starterNodes.filter(entry => !entry.parent).map(entry => entry.title);
  const colors = await Promise.all(mains.map(title => page.locator('.mindmap-node', { hasText: new RegExp(`^${title}`) }).evaluate(element => getComputedStyle(element).getPropertyValue('--branch').trim())));
  expect(colors).toEqual(palette.slice(0, mains.length));
});

test('folding a branch hides it behind a count and saves only the fold', async ({ page }) => {
  await openMap(page);
  const before = (await saves(page)).length;
  await page.getByRole('button', { name: 'Collapse Goals' }).click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length - 1);
  const expand = page.getByRole('button', { name: 'Expand Goals, 2 hidden' });
  await expect(expand).toHaveText('2');
  await expect.poll(async () => (await saves(page)).slice(before).find(record => record.recordType === 'MindMapNode')?.fields.collapsed?.value).toBe(1);
  const written = (await saves(page)).slice(before).find(record => record.recordType === 'MindMapNode')!;
  expect(Object.keys(written.fields).sort()).toEqual(['board', 'collapsed', 'modified', 'rev']);
  await expand.click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
});

test('zoom, pan, and fit move the view', async ({ page }) => {
  await openMap(page);
  const start = await viewport(page);
  await page.locator('.react-flow__controls-zoomin').click();
  await expect.poll(() => viewport(page)).not.toBe(start);
  const zoomed = await viewport(page);
  const pane = (await page.locator('.react-flow__pane').boundingBox())!;
  await page.mouse.move(pane.x + pane.width - 40, pane.y + 30);
  await page.mouse.down();
  await page.mouse.move(pane.x + pane.width - 140, pane.y + 90, { steps: 8 });
  await page.mouse.up();
  await expect.poll(() => viewport(page)).not.toBe(zoomed);
  await page.locator('.react-flow__controls-fitview').click();
  await expect.poll(() => viewport(page)).toBe(start);
});

test('on a phone the zoom controls show their icons and the node menu stays inside the canvas', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 860 });
  await openMap(page);
  for (const icon of await page.locator('.react-flow__controls-button svg').all()) {
    expect((await icon.boundingBox())!.width).toBeGreaterThanOrEqual(10);
  }
  const node = page.locator('.mindmap-node:not(.mindmap-root)').first();
  const nodeBox = (await node.boundingBox())!;
  await page.mouse.click(nodeBox.x + nodeBox.width - 4, nodeBox.y + 4, { button: 'right' });
  const menu = (await page.locator('.mindmap-menu').boundingBox())!;
  const canvas = (await page.locator('.mindmap-canvas').boundingBox())!;
  expect(menu.x).toBeGreaterThanOrEqual(canvas.x);
  expect(menu.x + menu.width).toBeLessThanOrEqual(canvas.x + canvas.width);
  expect(menu.y + menu.height).toBeLessThanOrEqual(canvas.y + canvas.height);
});

test('the map follows the dark theme', async ({ page }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await openMap(page);
  await expect(page.locator('.react-flow')).toHaveClass(/dark/);
});

test('renaming a map rewrites its heading and the name under Integrations', async ({ page }) => {
  await openMap(page);
  await page.getByRole('button', { name: 'Rename' }).click();
  const input = page.getByRole('textbox', { name: 'Mind map name' });
  await input.fill('Trips');
  await input.press('Enter');
  await expect(page.locator('.mindmap-root')).toHaveText('Trips');
  await expect.poll(async () => (await saves(page)).some(record => record.recordType === 'Note' && String(record.fields.body?.value).startsWith('# Trips\n'))).toBe(true);
  await expect(page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^Trips/ })).toBeVisible();
});

test('a map is not listed in All Notes, and removing it moves it to the Trash', async ({ page }) => {
  await openMap(page);
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row', { hasText: mapName })).toHaveCount(0);
  page.once('dialog', dialog => dialog.accept());
  await nav.getByRole('button', { name: new RegExp(`^${mapName}`) }).first().click({ button: 'right' });
  await page.getByRole('menuitem', { name: 'Remove Integration…' }).click();
  await expect.poll(async () => (await saves(page)).some(record => record.recordType === 'Note' && String(record.fields.path?.value).startsWith('_Trash/'))).toBe(true);
  await expect(nav.getByRole('button', { name: new RegExp(`^${mapName}`) })).toHaveCount(0);
});

test('adding Mind Map from the marketplace creates a named map with the starter branches', async ({ page }) => {
  await mockCloud(page, false);
  await page.goto('/?add=mindmap');
  const name = page.getByRole('textbox', { name: 'Map name' });
  await name.fill(mapName);
  await page.getByRole('button', { name: 'Create map' }).click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
  await expect.poll(async () => (await saves(page)).filter(record => record.recordType === 'MindMapNode').length).toBe(starterNodes.length);
  const id = await mapNoteID(mapName);
  const note = (await saves(page)).find(record => record.recordName === id)!;
  expect(note.fields.path.value).toBe(`${mapName}/Mind Map.md`);
  expect(String(note.fields.body.value)).toContain('<!-- dear-mindmap ');
});

const tabs = (page: Page) => page.getByRole('tablist', { name: 'Mind maps' }).getByRole('tab');
const noteSaves = async (page: Page, from = 0) => (await saves(page)).slice(from).filter(record => record.recordType === 'Note');
const extraMaps: ExtraMap[] = [
  { id: 'MAP-WORK', path: `${mapName}/Work.md`, body: mapBody({ name: 'Work', version: 1, rank: 'a0' }) },
  { id: 'MAP-TRIPS', path: `${mapName}/Trips.md`, body: mapBody({ name: 'Trips', version: 1, rank: 'a1' }) },
];

test('an existing map opens as the only tab and nothing is rewritten', async ({ page }) => {
  await openMap(page);
  await expect(tabs(page)).toHaveText([mapName]);
  await expect(tabs(page).first()).toHaveAttribute('aria-selected', 'true');
  await page.waitForTimeout(300);
  expect(await noteSaves(page)).toHaveLength(0);
});

test('the plus adds a blank map named Mind Map with its name open, and renaming it in place renames its tab', async ({ page }) => {
  await openMap(page);
  await page.getByRole('button', { name: 'New map' }).click();
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toHaveText('Mind Map');
  await expect(tabs(page)).toHaveText([mapName, 'Mind Map']);
  await expect(tabs(page).nth(1)).toHaveAttribute('aria-selected', 'true');
  await expect(page.locator('.react-flow__node')).toHaveCount(1);
  const created = (await noteSaves(page)).find(record => String(record.fields.path?.value).startsWith(`${mapName}/`))!;
  expect(created.fields.body.value).toBe('# Mind Map\n\n<!-- dear-mindmap {"v":1,"rank":"a0"} -->\n');

  await input.fill('Trips');
  await input.press('Enter');
  await expect(tabs(page)).toHaveText([mapName, 'Trips']);
  await expect(page.locator('.mindmap-name')).toHaveText('Trips');
  await expect.poll(async () => (await noteSaves(page)).some(record => record.recordName === created.recordName && String(record.fields.body?.value).startsWith('# Trips\n'))).toBe(true);

  await tabs(page).first().click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
  await page.keyboard.press('Alt+Digit2');
  await expect(tabs(page).nth(1)).toHaveAttribute('aria-selected', 'true');
  await expect(page.locator('.mindmap-root')).toHaveText('Trips');
});

test('double-clicking a tab renames its map, and the header follows', async ({ page }) => {
  await openMap(page);
  await tabs(page).first().dblclick();
  const input = page.getByRole('textbox', { name: 'Map name' });
  await input.fill('Goals for 2027');
  await input.press('Enter');
  await expect(tabs(page)).toHaveText(['Goals for 2027']);
  await expect(page.locator('.mindmap-root')).toHaveText('Goals for 2027');
  await expect(page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^Goals for 2027/ })).toBeVisible();
});

test('tabs reorder by keyboard and by drag, saving ranks only for the maps that move', async ({ page }) => {
  await openMap(page, extraMaps);
  await expect(tabs(page)).toHaveText([mapName, 'Work', 'Trips']);
  let before = (await saves(page)).length;
  await tabs(page).nth(2).click();
  await page.keyboard.press('Alt+Shift+ArrowLeft');
  await expect(tabs(page)).toHaveText([mapName, 'Trips', 'Work']);
  await expect.poll(async () => (await noteSaves(page, before)).map(record => String(record.fields.body?.value).match(/"rank":"(\w+)"/)?.[1]).sort()).toEqual(['a0', 'a2']);

  before = (await saves(page)).length;
  await tabs(page).nth(2).dragTo(tabs(page).first(), { targetPosition: { x: 4, y: 10 } });
  await expect(tabs(page)).toHaveText(['Work', mapName, 'Trips']);
  await expect.poll(async () => (await noteSaves(page, before)).length).toBe(1);
  expect((await noteSaves(page, before))[0].recordName).toBe('MAP-WORK');
});

test('closing a tab asks first, moves the map to the Trash, and Undo or Reopen brings it back', async ({ page }) => {
  await openMap(page, extraMaps.slice(0, 1));
  const work = page.locator('.mindmap-tab', { hasText: 'Work' });
  page.once('dialog', dialog => dialog.dismiss());
  await work.getByRole('button', { name: 'Close Work' }).click();
  await expect(tabs(page)).toHaveText([mapName, 'Work']);

  let before = (await saves(page)).length;
  page.once('dialog', dialog => dialog.accept());
  await work.getByRole('button', { name: 'Close Work' }).click();
  await expect(tabs(page)).toHaveText([mapName]);
  await expect.poll(async () => (await noteSaves(page, before)).find(record => record.recordName === 'MAP-WORK')?.fields.path?.value).toMatch(/^_Trash\//);
  expect(String((await noteSaves(page, before))[0].fields.body.value)).toContain(`"home":"${mapName}"`);

  before = (await saves(page)).length;
  await page.locator('.mindmap-tab-toast').getByRole('button', { name: 'Undo' }).click();
  await expect(tabs(page)).toHaveText([mapName, 'Work']);
  await expect.poll(async () => (await noteSaves(page, before)).find(record => record.recordName === 'MAP-WORK')?.fields.path?.value).toBe(`${mapName}/Work.md`);
  expect(String((await noteSaves(page, before))[0].fields.body.value)).not.toContain('"home"');

  for (const name of ['Work', mapName]) {
    page.once('dialog', dialog => dialog.accept());
    await page.locator('.mindmap-tab', { hasText: name }).getByRole('button', { name: `Close ${name}` }).click();
    await expect(page.locator('.mindmap-tab', { hasText: name })).toHaveCount(0);
  }
  await expect(page.getByRole('heading', { name: 'No maps open' })).toBeVisible();
  await page.getByRole('button', { name: 'Reopen', exact: true }).click();
  await page.getByRole('menuitem', { name: 'Work' }).click();
  await expect(tabs(page)).toHaveText(['Work']);
});

test('adding Mind Map from the marketplace when a map exists opens it instead of making another', async ({ page }) => {
  await mockCloud(page, true);
  await page.goto('/?add=mindmap');
  await expect(page.getByRole('button', { name: 'Create map' })).toHaveCount(0);
  await page.getByRole('button', { name: 'Open', exact: true }).click();
  await expect(tabs(page)).toHaveText([mapName]);
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
});

test('keyboard editing creates, renames, folds, deletes, and undoes/redoes nodes', async ({ page }) => {
  await openMap(page);
  const initialCount = starterNodes.length + 1;

  // Click Goals to select it, then Tab to add a child
  await page.locator('.mindmap-node', { hasText: /^Goals/ }).click();
  await page.keyboard.press('Tab');
  const inlineInput = page.getByRole('textbox', { name: 'Node title' });
  await expect(inlineInput).toBeVisible();
  await inlineInput.fill('Milestone');
  await inlineInput.press('Enter');
  await expect(page.locator('.react-flow__node')).toHaveCount(initialCount + 1);
  await expect(page.locator('.mindmap-node', { hasText: /^Milestone$/ })).toBeVisible();

  // Press Enter to add a sibling to Milestone
  await page.keyboard.press('Enter');
  await expect(inlineInput).toBeVisible();
  await inlineInput.fill('Deliverable');
  await inlineInput.press('Enter');
  await expect(page.locator('.react-flow__node')).toHaveCount(initialCount + 2);

  // Navigate left back to parent Goals, fold with Space, then unfold with Space
  await page.keyboard.press('ArrowLeft');
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toContainText('Goals');
  await page.keyboard.press('Space');
  await expect(page.locator('.mindmap-node', { hasText: /^Milestone$/ })).toHaveCount(0);
  await page.keyboard.press('Space');
  await expect(page.locator('.mindmap-node', { hasText: /^Milestone$/ })).toBeVisible();

  // Delete Deliverable with Backspace, then Undo and Redo
  await page.locator('.mindmap-node', { hasText: /^Deliverable$/ }).click();
  await page.keyboard.press('Backspace');
  await expect(page.locator('.mindmap-node', { hasText: /^Deliverable$/ })).toHaveCount(0);

  await page.getByRole('button', { name: 'Undo' }).click();
  await expect(page.locator('.mindmap-node', { hasText: /^Deliverable$/ })).toBeVisible();

  await page.getByRole('button', { name: 'Redo' }).click();
  await expect(page.locator('.mindmap-node', { hasText: /^Deliverable$/ })).toHaveCount(0);
});

test('adding and renaming a node edits its title in place, shown once in the node style', async ({ page }) => {
  await openMap(page);
  await page.locator('.mindmap-node', { hasText: /^Goals/ }).click();
  await page.keyboard.press('Tab');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toBeVisible();
  await expect(input).toHaveText('Idea');
  const editing = page.locator('.mindmap-node', { has: input });
  await expect(editing.locator('.mindmap-title')).toHaveCount(0);
  await expect(page.locator('.mindmap-title:visible', { hasText: /^Idea$/ })).toHaveCount(0);
  await expect.poll(() => selectedText(page)).toBe('Idea');
  const style = await input.evaluate(element => {
    const own = getComputedStyle(element);
    const node = getComputedStyle(element.closest('.mindmap-node')!);
    return { size: own.fontSize, nodeSize: node.fontSize, weight: own.fontWeight, nodeWeight: node.fontWeight, outline: own.outlineStyle, border: own.borderStyle, background: own.backgroundColor };
  });
  expect(style.size).toBe(style.nodeSize);
  expect(style.weight).toBe(style.nodeWeight);
  expect(style.outline).toBe('none');
  expect(style.border).toBe('none');
  expect(style.background).toBe('rgba(0, 0, 0, 0)');

  const before = (await editing.boundingBox())!.width;
  await page.keyboard.type('A much longer milestone title');
  await expect.poll(async () => (await editing.boundingBox())!.width).toBeGreaterThan(before);
  await expect(editing.locator('.mindmap-title')).toHaveCount(0);
  await input.press('Enter');
  const renamed = page.locator('.mindmap-node', { hasText: /^A much longer milestone title$/ });
  await expect(renamed).toBeVisible();
  await expect(renamed.locator('.mindmap-title')).toHaveCount(1);

  await renamed.dblclick();
  await expect(input).toHaveText('A much longer milestone title');
  await expect.poll(() => selectedText(page)).toBe('A much longer milestone title');
  await expect(editing.locator('.mindmap-title')).toHaveCount(0);
  await page.keyboard.press('Escape');
  await expect(renamed.locator('.mindmap-title')).toHaveCount(1);
});

test('Export downloads a PNG and a PDF of the whole map, not just the visible view', async ({ page }) => {
  await openMap(page);
  await page.locator('.react-flow__controls-zoomin').click();
  await page.locator('.react-flow__controls-zoomin').click();
  const rect = exportRect(layoutMap(mapName, await seedNodes(await mapNoteID(mapName), 1000)));
  const exportButton = page.locator('.mindmap-header').getByRole('button', { name: 'Export', exact: true });

  await exportButton.click();
  const pngDownload = page.waitForEvent('download');
  await page.getByRole('menuitem', { name: 'PNG Image' }).click();
  const png = await pngDownload;
  expect(png.suggestedFilename()).toBe(`${mapName}.png`);
  const pngBytes = await readFile(await png.path());
  expect([...pngBytes.subarray(0, 8)]).toEqual([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  expect(pngBytes.subarray(12, 16).toString('latin1')).toBe('IHDR');
  const pixels = exportScale(rect, pngScale);
  expect(pngBytes.readUInt32BE(16)).toBe(Math.round(rect.width * pixels));
  expect(pngBytes.readUInt32BE(20)).toBe(Math.round(rect.height * pixels));

  await exportButton.click();
  const pdfDownload = page.waitForEvent('download');
  await page.getByRole('menuitem', { name: 'PDF Document' }).click();
  const pdf = await pdfDownload;
  expect(pdf.suggestedFilename()).toBe(`${mapName}.pdf`);
  const pdfText = (await readFile(await pdf.path())).toString('latin1');
  expect(pdfText.startsWith('%PDF-')).toBe(true);
  expect(pdfText).toContain(`/MediaBox [0 0 ${rect.width} ${rect.height}]`);
  const density = exportScale(rect, pdfScale);
  expect(pdfText).toContain(`/Width ${Math.round(rect.width * density)} /Height ${Math.round(rect.height * density)}`);
  expect(pdfText.trimEnd().endsWith('%%EOF')).toBe(true);
});

test('dragging a node onto another node reparents it and saves to CloudKit', async ({ page }) => {
  await openMap(page);
  const before = (await saves(page)).length;
  const source = page.locator('.mindmap-node', { hasText: /^This month$/ });
  const target = page.locator('.mindmap-node', { hasText: /^Ideas/ });
  const sourceBox = (await source.boundingBox())!;
  const targetBox = (await target.boundingBox())!;
  const targetID = await target.getAttribute('data-node');

  await page.mouse.move(sourceBox.x + sourceBox.width / 2, sourceBox.y + sourceBox.height / 2);
  await page.mouse.down();
  await page.mouse.move(targetBox.x + targetBox.width / 2, targetBox.y + targetBox.height / 2, { steps: 10 });
  await page.mouse.up();

  await expect.poll(async () => {
    const written = (await saves(page)).slice(before).find(record => record.recordType === 'MindMapNode' && record.fields.parent?.value === targetID);
    return !!written;
  }).toBe(true);
});

const mapNode = (page: Page, title: string) => page.locator('.mindmap-node', { hasText: new RegExp(`^${title}`) });
const box = async (page: Page, title: string) => (await mapNode(page, title).boundingBox())!;

test('the node well adds a child in edit mode, and holding Option turns it into a fold arrow', async ({ page }) => {
  await openMap(page);
  const goals = mapNode(page, 'Goals');
  await goals.hover();
  await goals.getByRole('button', { name: 'Add child to Goals' }).click();
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toBeVisible();
  await input.fill('Step');
  await input.press('Enter');
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 2);
  expect(await mapNode(page, 'Step').evaluate(element => getComputedStyle(element).getPropertyValue('--branch').trim())).toBe(palette[0]);

  await goals.click();
  await page.keyboard.down('Alt');
  await goals.hover();
  await goals.getByRole('button', { name: 'Fold Goals' }).click();
  await page.keyboard.up('Alt');
  await expect(mapNode(page, 'Step')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Expand Goals, 3 hidden' })).toBeVisible();
});

test('the context menu offers node actions and focus mode shows one subtree with a way back', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Ideas').click({ button: 'right' });
  const menu = page.getByRole('menu', { name: 'Actions for Ideas' });
  await expect(menu.getByRole('menuitem')).toHaveText(['Add Child', 'Add Sibling', 'Detach', 'Fold', 'Create Connection', 'Enter Focus', 'Delete Node', 'Delete Single Node']);
  await menu.getByRole('menuitem', { name: 'Enter Focus' }).click();
  await expect(page.locator('.react-flow__node')).toHaveCount(3);
  await expect(page.locator('.mindmap-root')).toHaveText('Ideas');
  await expect(page.getByRole('navigation', { name: 'Focus path' })).toContainText(mapName);
  await page.getByRole('button', { name: 'Exit Focus' }).click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
  await expect(page.locator('.mindmap-root')).toHaveText(mapName);
});

test('Command-Down reorders, Option-Tab inserts a parent, and Option-Backspace deletes only that node', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'This month').click();
  await page.keyboard.press('ControlOrMeta+ArrowDown');
  await expect.poll(async () => (await box(page, 'This month')).y > (await box(page, 'This year')).y).toBe(true);

  await page.keyboard.press('Alt+Tab');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await input.fill('Soon');
  await input.press('Enter');
  await expect.poll(async () => (await box(page, 'This month')).x > (await box(page, 'Soon')).x + 40).toBe(true);

  await mapNode(page, 'Soon').click();
  await page.keyboard.press('Alt+Backspace');
  await expect(mapNode(page, 'Soon')).toHaveCount(0);
  await expect(mapNode(page, 'This month')).toBeVisible();
  await expect.poll(async () => Math.abs((await box(page, 'This month')).x - (await box(page, 'This year')).x) < 1).toBe(true);

  await page.getByRole('button', { name: 'Undo' }).click();
  await expect(mapNode(page, 'Soon')).toBeVisible();
  await expect.poll(async () => (await box(page, 'This month')).x > (await box(page, 'Soon')).x + 40).toBe(true);
});

const nodeSaves = async (page: Page, from: number, id: string) => (await saves(page)).slice(from).filter(record => record.recordType === 'MindMapNode' && record.recordName === id);

async function dragBy(page: Page, title: string, dx: number, dy: number, during?: () => Promise<void>) {
  const start = await box(page, title);
  await page.mouse.move(start.x + start.width / 2, start.y + start.height / 2);
  await page.mouse.down();
  await page.mouse.move(start.x + start.width / 2 + dx, start.y + start.height / 2 + dy, { steps: 30 });
  if (during) await during();
  await page.mouse.up();
}

test('a node stays exactly where it is dropped, even next to its slot, and Option-Command-R resets it', async ({ page }) => {
  await openMap(page);
  const id = (await mapNode(page, 'This month').getAttribute('data-node'))!;
  const home = await box(page, 'This month');

  let before = (await saves(page)).length;
  await dragBy(page, 'This month', 12, 8);
  await expect.poll(async () => (await nodeSaves(page, before, id)).length).toBe(1);
  expect(Math.abs((await box(page, 'This month')).x - home.x - 12)).toBeLessThan(3);
  expect(Math.abs((await box(page, 'This month')).y - home.y - 8)).toBeLessThan(3);
  await page.getByRole('button', { name: 'Undo' }).click();
  await expect.poll(async () => Math.abs((await box(page, 'This month')).x - home.x)).toBeLessThan(1);
  await expect.poll(async () => (await nodeSaves(page, before, id)).length).toBe(2);

  before = (await saves(page)).length;
  await dragBy(page, 'This month', 110, -60);
  await expect.poll(async () => (await box(page, 'This month')).x - home.x).toBeGreaterThan(60);
  await expect.poll(async () => (await nodeSaves(page, before, id)).length).toBe(1);
  const moved = (await nodeSaves(page, before, id))[0];
  expect(Object.keys(moved.fields).sort()).toEqual(['board', 'floating', 'modified', 'offsetX', 'offsetY', 'rev']);
  expect(Number(moved.fields.offsetX.value)).toBeGreaterThan(40);
  expect(Number(moved.fields.offsetY.value)).toBeLessThan(-20);
  expect(moved.fields.floating.value).toBe(0);

  before = (await saves(page)).length;
  await mapNode(page, 'This month').click();
  await page.keyboard.press('ControlOrMeta+Alt+r');
  await expect.poll(async () => Math.abs((await box(page, 'This month')).x - home.x)).toBeLessThan(1);
  await expect.poll(async () => (await nodeSaves(page, before, id))[0]?.fields.offsetX?.value).toBe(0);

  await page.getByRole('button', { name: 'Undo' }).click();
  await expect.poll(async () => (await box(page, 'This month')).x - home.x).toBeGreaterThan(60);
});

test('dragging the map name moves its branches with it and leaves a main node of its own in place', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Goals').click();
  await page.keyboard.press('Shift+Enter');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await input.fill('Side project');
  await input.press('Enter');
  const sideID = (await page.locator('.mindmap-root', { hasText: 'Side project' }).getAttribute('data-node'))!;
  await page.locator('.react-flow__controls-fitview').click();
  await page.waitForTimeout(300);
  const goals = await box(page, 'Goals');
  const side = await box(page, 'Side project');
  const before = (await saves(page)).length;

  await dragBy(page, mapName, 60, -30, async () => {
    await expect.poll(async () => (await box(page, 'Goals')).x - goals.x).toBeGreaterThan(50);
  });
  await expect.poll(async () => (await nodeSaves(page, before, sideID)).length).toBe(1);
  expect(Math.abs((await box(page, 'Goals')).x - goals.x - 60)).toBeLessThan(3);
  expect(Math.abs((await box(page, 'Goals')).y - goals.y + 30)).toBeLessThan(3);
  expect(Math.abs((await box(page, 'Side project')).x - side.x)).toBeLessThan(2);
  expect(Math.abs((await box(page, 'Side project')).y - side.y)).toBeLessThan(2);
  const moved = (await nodeSaves(page, before, sideID))[0];
  expect(Object.keys(moved.fields).sort()).toEqual(['board', 'floating', 'modified', 'offsetX', 'offsetY', 'rev']);
  expect(Number(moved.fields.offsetX.value)).toBeLessThan(0);
});

test('a drop just outside another node moves the node instead of reconnecting it', async ({ page }) => {
  await openMap(page);
  const id = (await mapNode(page, 'This month').getAttribute('data-node'))!;
  const source = await box(page, 'This month');
  const target = await box(page, 'Ideas');
  const before = (await saves(page)).length;
  await page.mouse.move(source.x + source.width / 2, source.y + source.height / 2);
  await page.mouse.down();
  await page.mouse.move(target.x + target.width / 2, target.y + target.height + 6, { steps: 30 });
  await expect(page.locator('.mindmap-drop-target')).toHaveCount(0);
  await page.mouse.up();
  await expect.poll(async () => (await nodeSaves(page, before, id)).length).toBe(1);
  const saved = (await nodeSaves(page, before, id))[0];
  expect(saved.fields.parent).toBeUndefined();
  expect(Object.keys(saved.fields)).toContain('offsetX');
});

test('dragging a node to the edge scrolls the view, and the node lands beyond the first view', async ({ page }) => {
  await openMap(page);
  const id = (await mapNode(page, 'This month').getAttribute('data-node'))!;
  const pane = (await page.locator('.react-flow__pane').boundingBox())!;
  const start = await box(page, 'This month');
  const view = await viewport(page);
  const before = (await saves(page)).length;
  await page.mouse.move(start.x + start.width / 2, start.y + start.height / 2);
  await page.mouse.down();
  await page.mouse.move(pane.x + pane.width - 8, start.y + start.height / 2, { steps: 12 });
  await expect.poll(() => viewport(page)).not.toBe(view);
  await page.waitForTimeout(400);
  await page.mouse.up();
  await expect.poll(async () => (await nodeSaves(page, before, id)).length).toBe(1);
  const saved = (await nodeSaves(page, before, id))[0];
  const zoom = Number(/scale\(([\d.]+)\)/.exec((await viewport(page)) ?? '')?.[1] ?? 1);
  const pointerTravel = pane.x + pane.width - 8 - (start.x + start.width / 2);
  expect(Number(saved.fields.offsetX.value) * zoom).toBeGreaterThan(pointerTravel + 40);
  expect(saved.fields.parent).toBeUndefined();
});

test('a new node or a node reached by keyboard outside the view is brought into view', async ({ page }) => {
  await openMap(page);
  const pane = (await page.locator('.react-flow__pane').boundingBox())!;
  await page.mouse.move(pane.x + 20, pane.y + pane.height / 2);
  await page.mouse.down();
  await page.mouse.move(pane.x + pane.width - 20, pane.y + pane.height / 2, { steps: 8 });
  await page.mouse.up();
  const inView = async (title: string) => {
    const item = await mapNode(page, title).boundingBox();
    return !!item && item.x >= pane.x && item.y >= pane.y && item.x + item.width <= pane.x + pane.width && item.y + item.height <= pane.y + pane.height;
  };
  expect(await inView('Goals')).toBe(false);

  await page.locator('.mindmap-canvas').focus();
  await page.keyboard.press('ArrowRight');
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toContainText('Goals');
  await expect.poll(() => inView('Goals')).toBe(true);

  await page.keyboard.press('Tab');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toBeVisible();
  await expect.poll(async () => {
    const item = await input.boundingBox();
    return !!item && item.x >= pane.x && item.x + item.width <= pane.x + pane.width;
  }).toBe(true);
  await expect.poll(() => inView('Goals')).toBe(true);
});

test('the canvas and its nodes draw no focus ring, and the selected node keeps its highlight', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Goals').click();
  await page.keyboard.press('ArrowDown');
  const canvas = page.locator('.mindmap-canvas');
  await expect(canvas).toBeFocused();
  expect(await canvas.evaluate(element => getComputedStyle(element).outlineStyle)).toBe('none');
  const wrappers = await page.locator('.react-flow__node').evaluateAll(list => list.map(element => [element.getAttribute('tabindex'), getComputedStyle(element).outlineStyle]));
  expect(wrappers.every(([tabindex, outline]) => tabindex === null && outline === 'none')).toBe(true);
  const selected = page.locator('.mindmap-node[data-selected="true"]');
  expect(await selected.evaluate(element => getComputedStyle(element).boxShadow)).not.toBe('none');
});

test('Shift-Return adds a main node of its own, and arrow keys move between main nodes', async ({ page }) => {
  await openMap(page);
  const before = (await saves(page)).length;
  await mapNode(page, 'Goals').click();
  await page.keyboard.press('Shift+Enter');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toBeVisible();
  await input.fill('Side project');
  await input.press('Enter');
  await expect(page.locator('.mindmap-root')).toHaveCount(2);
  await expect(page.locator('.mindmap-root', { hasText: 'Side project' })).toBeVisible();
  await expect(page.locator('.react-flow__edge')).toHaveCount(starterNodes.length);
  await expect.poll(async () => (await saves(page)).slice(before).find(record => record.recordType === 'MindMapNode' && record.fields.floating?.value === 1)?.fields.parent?.value).toBe('');
  expect((await box(page, 'Side project')).y).toBeGreaterThan((await box(page, 'Reading')).y);

  await page.keyboard.press('Tab');
  await input.fill('First step');
  await input.press('Enter');
  await expect(page.locator('.react-flow__edge')).toHaveCount(starterNodes.length + 1);
  await page.keyboard.press('ArrowLeft');
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toContainText('Side project');
  await page.keyboard.press('ArrowUp');
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toHaveText(mapName);
});

test('Shift-Command-D and pressing d while dragging detach a subtree into its own main node, and undo reattaches it', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Ideas').click();
  await page.keyboard.press('ControlOrMeta+Shift+d');
  await expect(page.locator('.mindmap-root', { hasText: 'Ideas' })).toBeVisible();
  await expect(page.locator('.react-flow__edge')).toHaveCount(starterNodes.length - 1);
  await page.getByRole('button', { name: 'Undo' }).click();
  await expect(page.locator('.mindmap-root')).toHaveCount(1);
  await expect(page.locator('.react-flow__edge')).toHaveCount(starterNodes.length);

  const id = (await mapNode(page, 'Team').getAttribute('data-node'))!;
  const before = (await saves(page)).length;
  await dragBy(page, 'Team', -40, 120, () => page.keyboard.press('d'));
  await expect(page.locator('.mindmap-root', { hasText: 'Team' })).toBeVisible();
  await expect.poll(async () => (await nodeSaves(page, before, id))[0]?.fields.floating?.value).toBe(1);
  expect((await nodeSaves(page, before, id))[0].fields.parent.value).toBe('');
});

test('Space while dragging connects to the node under the pointer at once', async ({ page }) => {
  await openMap(page);
  const id = (await mapNode(page, 'Books').getAttribute('data-node'))!;
  const targetID = await mapNode(page, 'Goals').getAttribute('data-node');
  const target = await box(page, 'Goals');
  const source = await box(page, 'Books');
  const before = (await saves(page)).length;
  await page.mouse.move(source.x + source.width / 2, source.y + source.height / 2);
  await page.mouse.down();
  await page.mouse.move(target.x + target.width / 2, target.y + target.height / 2, { steps: 12 });
  await page.keyboard.press('Space');
  await expect.poll(async () => (await nodeSaves(page, before, id))[0]?.fields.parent?.value).toBe(targetID);
  await page.mouse.move(target.x + 300, target.y + 200, { steps: 4 });
  await page.mouse.up();
  await page.waitForTimeout(200);
  expect(await nodeSaves(page, before, id)).toHaveLength(1);
});

/** Gives "This month" a child, so Goals holds two levels of subnodes. */
async function nestUnderGoals(page: Page) {
  await mapNode(page, 'This month').click();
  await page.keyboard.press('Tab');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await input.fill('Week');
  await input.press('Enter');
  await expect(mapNode(page, 'Week')).toBeVisible();
}

const goalsBranch = ['Goals', 'This month', 'This year', 'Week'];

test('hovering a node shows a minus that deletes it and every subnode, and the map name has none', async ({ page }) => {
  await openMap(page);
  await nestUnderGoals(page);
  const root = page.locator('.mindmap-root');
  await root.hover();
  await expect(root.getByRole('button', { name: /^Delete / })).toHaveCount(0);

  const goals = mapNode(page, 'Goals');
  const remove = goals.getByRole('button', { name: 'Delete Goals and its subnodes' });
  await expect(remove).toHaveCSS('opacity', '0');
  await goals.hover();
  await expect(remove).toHaveCSS('opacity', '1');
  await expect(mapNode(page, 'Week').getByRole('button', { name: 'Delete Week' })).toHaveCount(1);

  const before = (await saves(page)).length;
  await remove.click();
  for (const title of goalsBranch) await expect(mapNode(page, title)).toHaveCount(0);
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 2 - goalsBranch.length);
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toHaveText(mapName);
  await expect.poll(async () => (await saves(page)).slice(before).filter(record => record.recordType === 'MindMapNode' && Number(record.fields.trashed?.value) > 0).length).toBe(goalsBranch.length);

  await page.keyboard.press('ControlOrMeta+z');
  for (const title of goalsBranch) await expect(mapNode(page, title)).toBeVisible();
});

test('Delete removes the highlighted node and its subnodes, but edits text while a title is open', async ({ page }) => {
  await openMap(page);
  await nestUnderGoals(page);

  await mapNode(page, 'This year').click();
  await page.keyboard.press('F2');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toHaveText('This year');
  await expect(input).toBeFocused();
  await expect.poll(() => selectedText(page)).toBe('This year');
  await input.fill('This years');
  await input.press('Backspace');
  await expect(input).toHaveText('This year');
  await input.press('ArrowLeft');
  await input.press('Delete');
  await expect(input).toHaveText('This yea');
  await input.press('Escape');
  await expect(mapNode(page, 'This year')).toBeVisible();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 2);

  await mapNode(page, 'Goals').click();
  await page.keyboard.press('Delete');
  for (const title of goalsBranch) await expect(mapNode(page, title)).toHaveCount(0);
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toHaveCount(1);
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toHaveText(mapName);

  await page.keyboard.press('Delete');
  await expect(page.locator('.mindmap-root')).toHaveText(mapName);
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 2 - goalsBranch.length);
});

test('Shift-click and Shift-arrow extend the selection, and Backspace deletes it as one undo step', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Links').click();
  await page.keyboard.press('Shift+ArrowDown');
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toHaveCount(2);
  await mapNode(page, 'Sketches').click({ modifiers: ['Shift'] });
  await expect(page.locator('.mindmap-node[data-selected="true"]')).toHaveCount(3);
  await page.keyboard.press('Backspace');
  for (const title of ['Links', 'Books', 'Sketches']) await expect(mapNode(page, title)).toHaveCount(0);
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length - 2);
  await page.getByRole('button', { name: 'Undo' }).click();
  for (const title of ['Links', 'Books', 'Sketches']) await expect(mapNode(page, title)).toBeVisible();
});

const linkSaves = async (page: Page, from: number) => (await saves(page)).slice(from).filter(record => record.recordType === 'MindMapConnection');
const lastLinkField = async (page: Page, from: number, field: string) => (await linkSaves(page, from)).filter(record => field in record.fields).at(-1)?.fields[field]?.value;

test('Command-L connects two nodes, and the line is selected, styled, titled, bent, deleted, and undone', async ({ page }) => {
  await openMap(page);
  const goals = (await mapNode(page, 'Goals').getAttribute('data-node'))!;
  const ideas = (await mapNode(page, 'Ideas').getAttribute('data-node'))!;
  await mapNode(page, 'Goals').click();
  let before = (await saves(page)).length;
  await page.keyboard.press('ControlOrMeta+l');
  await expect(page.getByText('Choose a node to connect to Goals.')).toBeVisible();
  await mapNode(page, 'Ideas').click();
  await expect(page.locator('.mindmap-link')).toHaveCount(1);
  await expect.poll(async () => (await linkSaves(page, before)).length).toBeGreaterThan(0);
  const created = (await linkSaves(page, before))[0];
  expect(created.fields.fromNode?.value).toBe(goals);
  expect(created.fields.toNode?.value).toBe(ideas);
  expect(created.fields.endMarker?.value).toBe('arrow');
  expect((created.fields.board?.value as { recordName: string }).recordName).toBe(await mapNoteID(mapName));

  const bar = page.getByRole('toolbar', { name: 'Connection' });
  await expect(bar).toBeVisible();
  before = (await saves(page)).length;
  await bar.getByRole('combobox', { name: /^End/ }).selectOption('dot');
  await expect.poll(() => lastLinkField(page, before, 'endMarker')).toBe('dot');
  await bar.getByRole('combobox', { name: /^Width/ }).selectOption('4');
  await expect.poll(() => lastLinkField(page, before, 'lineWidth')).toBe(4);
  await bar.getByRole('checkbox', { name: 'Dashed' }).uncheck();
  await expect.poll(() => lastLinkField(page, before, 'dashed')).toBe(0);
  await expect(page.locator('.mindmap-link-line')).not.toHaveAttribute('style', /dasharray/);

  await bar.getByRole('button', { name: 'Add Title' }).click();
  await page.getByRole('textbox', { name: 'Connection title' }).fill('feeds');
  await page.keyboard.press('Enter');
  await expect(page.locator('.mindmap-link-title')).toHaveText('feeds');
  await expect.poll(() => lastLinkField(page, before, 'title')).toBe('feeds');

  const handle = page.getByRole('button', { name: 'Bend connection' });
  const at = (await handle.boundingBox())!;
  await page.mouse.move(at.x + at.width / 2, at.y + at.height / 2);
  await page.mouse.down();
  await page.mouse.move(at.x + at.width / 2 + 80, at.y + at.height / 2, { steps: 10 });
  await page.mouse.up();
  await expect.poll(async () => Number(await lastLinkField(page, before, 'curveX'))).toBeGreaterThan(40);
  await handle.dblclick();
  await expect.poll(() => lastLinkField(page, before, 'curveX')).toBe(0);
  const middle = (await handle.boundingBox())!;
  const pane = page.locator('.react-flow__pane');
  const paneBefore = (await pane.boundingBox())!;

  await pane.click({ position: { x: 8, y: 8 } });
  await expect(bar).toHaveCount(0);
  // Clearing the selection redraws the lines, and hiding the bar moves the canvas, so click where the line is now.
  await expect(page.locator('.mindmap-link-hit')).toHaveCount(1);
  const paneAfter = (await pane.boundingBox())!;
  await page.mouse.click(middle.x + middle.width / 2 + paneAfter.x - paneBefore.x, middle.y + middle.height / 2 + paneAfter.y - paneBefore.y);
  await expect(bar).toBeVisible();
  await page.keyboard.press('Backspace');
  await expect(page.locator('.mindmap-link')).toHaveCount(0);
  await expect.poll(async () => Number(await lastLinkField(page, before, 'trashed'))).toBeGreaterThan(0);
  await page.getByRole('button', { name: 'Undo' }).click();
  await expect(page.locator('.mindmap-link')).toHaveCount(1);
  await expect(page.locator('.mindmap-link-title')).toHaveText('feeds');
  await expect.poll(() => lastLinkField(page, before, 'trashed')).toBe(0);
});

test('Shift-drag from one node to another connects them, and deleting a node takes its lines with it until undo', async ({ page }) => {
  await openMap(page);
  const start = await box(page, 'This year');
  const end = await box(page, 'Books');
  const before = (await saves(page)).length;
  await page.keyboard.down('Shift');
  await page.mouse.move(start.x + start.width / 2, start.y + start.height / 2);
  await page.mouse.down();
  await page.mouse.move(end.x + end.width / 2, end.y + end.height / 2, { steps: 30 });
  await page.mouse.up();
  await page.keyboard.up('Shift');
  await expect(page.locator('.mindmap-link')).toHaveCount(1);
  await expect.poll(async () => (await linkSaves(page, before)).length).toBeGreaterThan(0);
  expect(Math.abs((await box(page, 'This year')).x - start.x)).toBeLessThan(1);

  await page.locator('.react-flow__pane').click({ position: { x: 8, y: 8 } });
  await mapNode(page, 'Books').click();
  await page.keyboard.press('Backspace');
  await expect(mapNode(page, 'Books')).toHaveCount(0);
  await expect(page.locator('.mindmap-link')).toHaveCount(0);
  await expect.poll(async () => Number(await lastLinkField(page, before, 'trashed'))).toBeGreaterThan(0);
  await page.getByRole('button', { name: 'Undo' }).click();
  await expect(mapNode(page, 'Books')).toBeVisible();
  await expect(page.locator('.mindmap-link')).toHaveCount(1);
});

test('the node menu offers Create Connection, and a line to a parent or child is refused', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Goals').click({ button: 'right' });
  await page.getByRole('menuitem', { name: 'Create Connection' }).click();
  await mapNode(page, 'This month').click();
  await expect(page.locator('.mindmap-link')).toHaveCount(0);
  await expect(page.getByText('Choose a node to connect to Goals.')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.getByText('Choose a node to connect to Goals.')).toHaveCount(0);
});

const selectedNodes = (page: Page) => page.locator('.mindmap-node[data-selected="true"]');

/** A spot in the top-right corner of the canvas, where the starter map draws nothing. */
async function emptySpot(page: Page) {
  const pane = (await page.locator('.react-flow__pane').boundingBox())!;
  return { x: pane.x + pane.width - 40, y: pane.y + 30 };
}

test('clicking empty canvas clears the selection, and Delete or Backspace then deletes nothing', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Links').click();
  await mapNode(page, 'Books').click({ modifiers: ['Shift'] });
  await expect(selectedNodes(page)).toHaveCount(2);
  const spot = await emptySpot(page);
  await page.mouse.click(spot.x, spot.y);
  await expect(selectedNodes(page)).toHaveCount(0);

  await mapNode(page, 'Goals').click();
  await expect(selectedNodes(page)).toHaveCount(1);
  await page.mouse.click(spot.x, spot.y);
  await expect(selectedNodes(page)).toHaveCount(0);
  await expect(page.locator('.mindmap-canvas')).toBeFocused();
  const before = (await saves(page)).length;
  await page.keyboard.press('Backspace');
  await page.keyboard.press('Delete');
  await page.waitForTimeout(200);
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
  expect((await saves(page)).slice(before)).toHaveLength(0);
});

test('clicking a node, its fold control, or its well, or panning the canvas, keeps a selection', async ({ page }) => {
  await openMap(page);
  const goals = mapNode(page, 'Goals');
  await goals.click();
  await expect(selectedNodes(page)).toContainText('Goals');
  await page.getByRole('button', { name: 'Collapse Goals' }).click();
  await expect(selectedNodes(page)).toHaveCount(1);
  await expect(selectedNodes(page)).toContainText('Goals');
  await page.getByRole('button', { name: 'Expand Goals, 2 hidden' }).click();
  await expect(selectedNodes(page)).toContainText('Goals');

  const spot = await emptySpot(page);
  const view = await viewport(page);
  await page.mouse.move(spot.x, spot.y);
  await page.mouse.down();
  await page.mouse.move(spot.x - 100, spot.y + 60, { steps: 8 });
  await page.mouse.up();
  await expect.poll(() => viewport(page)).not.toBe(view);
  await expect(selectedNodes(page)).toContainText('Goals');

  await goals.hover();
  await goals.getByRole('button', { name: 'Add child to Goals' }).click();
  await expect(page.getByRole('textbox', { name: 'Node title' })).toBeVisible();
  await expect(selectedNodes(page)).toHaveCount(1);
});

const titleInput = (page: Page) => page.getByRole('textbox', { name: 'Node title' });
const styleButton = (page: Page, name: string) => page.getByRole('group', { name: 'Text style' }).getByRole('button', { name });
const titleSaves = async (page: Page, from: number, id: string) => (await nodeSaves(page, from, id)).flatMap(record => (record.fields.title ? [record.fields.title.value] : []));
/** A node by its id, so it is still found after its title changes. */
async function nodeByTitle(page: Page, title: string) {
  const id = (await mapNode(page, title).getAttribute('data-node'))!;
  return { id, node: page.locator(`.mindmap-node[data-node="${id}"]`) };
}
/** Opens a node's title, with all of it selected and ready to type over. */
async function openTitle(page: Page, node: ReturnType<Page['locator']>, text: string) {
  await node.dblclick();
  await expect.poll(() => selectedText(page)).toBe(text);
}

test('a title wraps after 40 characters as it is typed and once it is saved, and Shift-Return or Line Break adds a line', async ({ page }) => {
  await openMap(page);
  const { id, node } = await nodeByTitle(page, 'Goals');
  const input = titleInput(page);
  const oneLine = (await node.boundingBox())!.height;
  const before = (await saves(page)).length;
  await expect(styleButton(page, 'Line Break')).toBeDisabled();

  await openTitle(page, node, 'Goals');
  await page.keyboard.type('Ship the new release before the end of the month');
  await expect(input.locator('.mindmap-wrap')).toHaveCount(1);
  await expect(input).toHaveText('Ship the new release before the end of the month');
  await expect.poll(async () => (await node.boundingBox())!.height / oneLine).toBeCloseTo(50 / 34, 1);

  await page.keyboard.press('Shift+Enter');
  await page.keyboard.type('Then rest');
  await styleButton(page, 'Line Break').click();
  await expect(input).toBeFocused();
  await page.keyboard.type('and plan');
  await expect.poll(async () => (await node.boundingBox())!.height / oneLine).toBeCloseTo(82 / 34, 1);
  await page.keyboard.press('Enter');
  await expect(input).toHaveCount(0);
  await expect(node.locator('.mindmap-line')).toHaveText(['Ship the new release before the end of', 'the month', 'Then rest', 'and plan']);
  await expect.poll(() => titleSaves(page, before, id)).toEqual(['Ship the new release before the end of the month\nThen rest\nand plan']);
  await expect.poll(async () => (await node.boundingBox())!.height / oneLine).toBeCloseTo(82 / 34, 1);
  await expect(page.getByRole('button', { name: 'Collapse Ship the new release before the end of the month Then rest and plan' })).toBeVisible();
});

test('Backspace at the start of a wrapped line joins the words, and typing anywhere wraps the lines again', async ({ page }) => {
  await openMap(page);
  const { node } = await nodeByTitle(page, 'Goals');
  const input = titleInput(page);
  await openTitle(page, node, 'Goals');
  await page.keyboard.type('Ship the new release before the end of the month');
  for (let i = 0; i < 'the month'.length; i++) await page.keyboard.press('ArrowLeft');
  await page.keyboard.press('Backspace');
  await expect(input).toHaveText('Ship the new release before the end ofthe month');
  await page.keyboard.type(' all of ');
  await expect(input).toHaveText('Ship the new release before the end of all of the month');
  await expect(input.locator('.mindmap-wrap')).toHaveCount(1);
  await page.keyboard.press('ControlOrMeta+z');
  await expect(input).toHaveText('Ship the new release before the end ofthe month');
  await page.keyboard.press('ControlOrMeta+Shift+z');
  await expect(input).toHaveText('Ship the new release before the end of all of the month');
  await page.keyboard.press('Escape');
  await expect(node.locator('.mindmap-title')).toHaveText('Goals');
});

test('Control or Command with B, I, and U, and the header buttons, style every selected node as one undo step', async ({ page }) => {
  await openMap(page);
  const goals = await nodeByTitle(page, 'Goals');
  const ideas = await nodeByTitle(page, 'Ideas');
  const before = (await saves(page)).length;
  await goals.node.click();
  await expect(styleButton(page, 'Bold')).toHaveAttribute('aria-pressed', 'false');
  await page.keyboard.press('ControlOrMeta+b');
  await expect(goals.node.locator('.mindmap-title strong')).toHaveText('Goals');
  await expect(styleButton(page, 'Bold')).toHaveAttribute('aria-pressed', 'true');
  await expect.poll(() => titleSaves(page, before, goals.id)).toEqual(['**Goals**']);

  await ideas.node.click({ modifiers: ['Shift'] });
  await expect(styleButton(page, 'Bold')).toHaveAttribute('aria-pressed', 'false');
  await styleButton(page, 'Underline').click();
  await expect(goals.node.locator('.mindmap-title strong u')).toHaveText('Goals');
  await expect(ideas.node.locator('.mindmap-title u')).toHaveText('Ideas');
  await page.keyboard.press('ControlOrMeta+i');
  await expect(ideas.node.locator('.mindmap-title em u')).toHaveText('Ideas');
  await expect.poll(() => titleSaves(page, before, ideas.id)).toEqual(['<u>Ideas</u>', '*<u>Ideas</u>*']);

  await page.keyboard.press('ControlOrMeta+z');
  await page.keyboard.press('ControlOrMeta+z');
  await expect(ideas.node.locator('.mindmap-title').locator('em, u, strong')).toHaveCount(0);
  await expect(goals.node.locator('.mindmap-title u')).toHaveCount(0);
  await expect(goals.node.locator('.mindmap-title strong')).toHaveText('Goals');
});

test('in an open title the styles apply to the selected text, or with none selected to what is typed next', async ({ page }) => {
  await openMap(page);
  const { id, node } = await nodeByTitle(page, 'Goals');
  const input = titleInput(page);
  const before = (await saves(page)).length;
  await openTitle(page, node, 'Goals');
  await page.keyboard.press('ArrowRight');
  await page.keyboard.press('ControlOrMeta+i');
  await expect(styleButton(page, 'Italic')).toHaveAttribute('aria-pressed', 'true');
  await page.keyboard.type(' now');
  await page.keyboard.press('ControlOrMeta+i');
  await page.keyboard.type(' or later');
  await expect(input.locator('i')).toHaveText('now');
  await expect(styleButton(page, 'Italic')).toHaveAttribute('aria-pressed', 'false');

  for (let i = 0; i < 'later'.length; i++) await page.keyboard.press('Shift+ArrowLeft');
  await expect.poll(() => selectedText(page)).toBe('later');
  await styleButton(page, 'Bold').click();
  await expect(input).toBeFocused();
  await expect(input.locator('b')).toHaveText('later');
  await expect.poll(() => selectedText(page)).toBe('later');
  await expect(styleButton(page, 'Bold')).toHaveAttribute('aria-pressed', 'true');
  await page.keyboard.press('ControlOrMeta+u');
  await expect(input.locator('b u')).toHaveText('later');

  await page.keyboard.press('Enter');
  await expect.poll(() => titleSaves(page, before, id)).toEqual(['Goals *now* or **<u>later</u>**']);
  await expect(node.locator('.mindmap-title')).toHaveText('Goals now or later');
  await expect(node.locator('.mindmap-title strong u')).toHaveText('later');
});

test('pasted text keeps its line breaks and leaves its formatting behind, and typed stars stay stars', async ({ page }) => {
  await openMap(page);
  const { id, node } = await nodeByTitle(page, 'Goals');
  const input = titleInput(page);
  const before = (await saves(page)).length;
  await openTitle(page, node, 'Goals');
  await input.evaluate(element => {
    const data = new DataTransfer();
    data.setData('text/plain', 'One\r\nTwo');
    data.setData('text/html', '<h1>One</h1><h1>Two</h1>');
    element.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
  });
  await page.keyboard.type(' *is* two');
  await page.keyboard.press('Enter');
  await expect(node.locator('.mindmap-line')).toHaveText(['One', 'Two *is* two']);
  await expect.poll(() => titleSaves(page, before, id)).toEqual(['One\nTwo \\*is\\* two']);
});

test('the map name takes line breaks and styles at the center, while its tab and sidebar name stay one plain line', async ({ page }) => {
  await openMap(page);
  const root = page.locator('.mindmap-root');
  const before = (await saves(page)).length;
  const bodies = async () => (await noteSaves(page, before)).map(record => String(record.fields.body?.value));
  await openTitle(page, root, mapName);
  await page.keyboard.type('Plans');
  await page.keyboard.press('Shift+Enter');
  await page.keyboard.type('for 2027');
  await page.keyboard.press('Enter');
  await expect(root.locator('.mindmap-line')).toHaveText(['Plans', 'for 2027']);
  await expect(tabs(page)).toHaveText(['Plans for 2027']);
  await expect(page.locator('.mindmap-name')).toHaveText('Plans for 2027');
  await expect(page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^Plans for 2027/ })).toBeVisible();
  await expect.poll(bodies).toEqual(['# Plans for 2027\n\n<!-- dear-mindmap {"v":1,"label":"Plans\\nfor 2027"} -->\n']);

  // Two changes at once save in order, and undoing them both puts the saved note back.
  await page.keyboard.press('ControlOrMeta+i');
  await page.keyboard.press('ControlOrMeta+u');
  await expect(root.locator('.mindmap-line em u')).toHaveText(['Plans', 'for 2027']);
  await page.keyboard.press('ControlOrMeta+z');
  await page.keyboard.press('ControlOrMeta+z');
  await expect(root.locator('.mindmap-title').locator('em, u')).toHaveCount(0);
  await expect.poll(async () => (await bodies()).slice(-1)).toEqual(['# Plans for 2027\n\n<!-- dear-mindmap {"v":1,"label":"Plans\\nfor 2027"} -->\n']);
  await expect.poll(async () => (await bodies()).length).toBe(5);
  await page.keyboard.press('ControlOrMeta+z');
  await expect(root).toHaveText(mapName);
  await expect(tabs(page)).toHaveText([mapName]);
});

test('clicking empty canvas while a title is open saves the title, then clears the selection', async ({ page }) => {
  await openMap(page);
  await mapNode(page, 'Goals').click();
  await page.keyboard.press('Tab');
  const input = page.getByRole('textbox', { name: 'Node title' });
  await expect(input).toBeVisible();
  await input.fill('Milestone');
  const spot = await emptySpot(page);
  await page.mouse.click(spot.x, spot.y);
  await expect(input).toHaveCount(0);
  await expect(mapNode(page, 'Milestone')).toBeVisible();
  await expect(selectedNodes(page)).toHaveCount(0);
  await expect.poll(async () => (await saves(page)).some(record => record.recordType === 'MindMapNode' && record.fields.title?.value === 'Milestone')).toBe(true);
});
