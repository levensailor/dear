import { readFile } from 'node:fs/promises';
import { expect, test, type Page } from '@playwright/test';
import { exportRect, exportScale, pdfScale, pngScale } from '../src/mindmap/export.ts';
import { layoutMap, mapBody, mapNoteID, palette, seedNodes, starterNodes } from '../src/mindmap/model.ts';

type Saved = { recordName: string; recordType?: string; fields: Record<string, { value: unknown }> };

const mapName = 'Plans';

async function mockCloud(page: Page, withMap: boolean) {
  const mapID = await mapNoteID(mapName);
  const nodes = withMap ? await seedNodes(mapID, 1000) : [];
  const body = mapBody({ name: mapName, version: 1 });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const mapID = ${JSON.stringify(mapID)};
    let version = 1;
    const changed = new Set();
    const records = {};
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

async function openMap(page: Page) {
  await mockCloud(page, true);
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: new RegExp(`^${mapName}`) }).first().click();
  await expect(page.locator('.react-flow__node')).toHaveCount(starterNodes.length + 1);
}

const saves = (page: Page) => page.evaluate(() => (window as unknown as { saves: Saved[] }).saves);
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
  await expect(menu.getByRole('menuitem')).toHaveText(['Add Child', 'Add Sibling', 'Fold', 'Enter Focus', 'Delete Node', 'Delete Single Node']);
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
