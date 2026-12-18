import { expect, test, type Page } from '@playwright/test';
import { boardBody, boardNoteID, type BoardDoc } from '../src/kanban/model.ts';

type Saved = { recordName: string; recordType?: string; fields: Record<string, { value: unknown }> };

async function openBoard(page: Page, withCopy = false) {
  const boardID = await boardNoteID('Work');
  const doc: BoardDoc = { name: 'Work', version: 2, cards: [], deleted: [], lanes: [
    { id: 'L1', name: 'To do', rank: 'a0', rev: 1 },
    { id: 'L2', name: 'Done', rank: 'a1', rev: 1 },
  ] };
  const body = boardBody(doc);
  const copyBody = boardBody({ ...doc, name: 'Work (conflict copy)', lanes: [doc.lanes[0], { id: 'L3', name: 'Later', rank: 'a1', rev: 2 }] });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const boardID = ${JSON.stringify(boardID)};
    let version = 1;
    const changed = new Set();
    const records = {
      [boardID]: { recordName: boardID, recordType: 'Note', recordChangeTag: 't1', fields: {
        path: { value: 'Work/Board.md' }, body: { value: ${JSON.stringify(body)} }, modified: { value: 1000 }, pinned: { value: 0 } } },
      C1: { recordName: 'C1', recordType: 'KanbanCard', recordChangeTag: 'c1', fields: card('L1', 'a0', 'Write brief') },
      C2: { recordName: 'C2', recordType: 'KanbanCard', recordChangeTag: 'c2', fields: card('L1', 'a1', 'Review') },
    };
    if (${withCopy}) {
      records['COPY'] = { recordName: 'COPY', recordType: 'Note', recordChangeTag: 'k1', fields: {
        path: { value: 'Work/Work (conflict copy).md' }, body: { value: ${JSON.stringify(copyBody)} }, modified: { value: 2000 }, pinned: { value: 0 } } };
      records['C3'] = { recordName: 'C3', recordType: 'KanbanCard', recordChangeTag: 'c3', fields: { ...card('L3', 'a0', 'From the copy'), board: { value: { recordName: 'COPY' } } } };
    }
    function card(lane, rank, title) {
      return { board: { value: { recordName: boardID } }, lane: { value: lane }, rank: { value: rank }, title: { value: title },
        text: { value: '' }, rev: { value: 1 }, trashed: { value: 0 }, modified: { value: 1000 } };
    }
    window.saves = [];
    // Another device moves a card: the next poll returns only that record.
    window.remoteMove = (id, lane, rank) => {
      records[id] = { ...records[id], recordChangeTag: 't' + (++version), fields: { ...records[id].fields, lane: { value: lane }, rank: { value: rank }, rev: { value: 9 } } };
      changed.add(id);
    };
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
        const results = (Array.isArray(input) ? input : [input]).map(save);
        return { records: results };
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
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^Work/ }).first().click();
  await expect(page.locator('.kanban-lane')).toHaveCount(withCopy ? 3 : 2);
}

const saves = (page: Page) => page.evaluate(() => (window as unknown as { saves: Saved[] }).saves);
const laneOf = (page: Page, title: string) => page.locator('.kanban-lane', { has: page.locator('.kanban-card-title', { hasText: title }) }).getAttribute('data-lane');

async function drag(page: Page, from: { x: number; y: number }, to: { x: number; y: number }) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(from.x + 4, from.y + 4, { steps: 2 });
  await page.mouse.move(to.x, to.y, { steps: 12 });
  await page.mouse.up();
}

test('a card dragged to another lane saves only that card', async ({ page }) => {
  await openBoard(page);
  const card = page.locator('[data-card="C1"]');
  const done = page.locator('[data-lane="L2"] .kanban-cards');
  const from = (await card.boundingBox())!;
  const to = (await done.boundingBox())!;
  const before = (await saves(page)).length;
  await drag(page, { x: from.x + 20, y: from.y + from.height / 2 }, { x: to.x + to.width / 2, y: to.y + 20 });
  await expect.poll(() => laneOf(page, 'Write brief')).toBe('L2');
  await expect.poll(async () => (await saves(page)).slice(before).some(record => record.recordName === 'C1' && record.fields.lane?.value === 'L2')).toBe(true);
  const written = (await saves(page)).slice(before);
  expect(written.every(record => record.recordType === 'KanbanCard')).toBe(true);
  expect(Object.keys(written.find(record => record.recordName === 'C1')!.fields).sort()).toEqual(['board', 'lane', 'modified', 'rank', 'rev']);
});

test('the card menu moves a card without dragging, and Undo brings a removed card back', async ({ page }) => {
  await openBoard(page);
  await page.getByRole('button', { name: 'Move or remove Review' }).click();
  await page.getByRole('menuitem', { name: 'Move to Done' }).click();
  await expect.poll(() => laneOf(page, 'Review')).toBe('L2');
  await expect(page.locator('[data-card="C2"]')).toBeFocused();
  await page.getByRole('button', { name: 'Move or remove Write brief' }).click();
  await page.getByRole('menuitem', { name: 'Remove' }).click();
  await expect(page.locator('[data-card="C1"]')).toHaveCount(0);
  await page.locator('.kanban-undo').getByRole('button', { name: 'Undo' }).click();
  await expect(page.locator('[data-card="C1"]')).toBeVisible();
  await expect.poll(async () => (await saves(page)).filter(record => record.recordName === 'C1').map(record => record.fields.trashed?.value)).toEqual([expect.any(Number), 0]);
});

test('dragging a card far off its lane removes it, and a new card opens for its name', async ({ page }) => {
  await openBoard(page);
  const card = (await page.locator('[data-card="C2"]').boundingBox())!;
  const board = (await page.locator('.kanban-board').boundingBox())!;
  await drag(page, { x: card.x + 20, y: card.y + card.height / 2 }, { x: board.x + board.width - 24, y: board.y + 60 });
  await expect(page.locator('[data-card="C2"]')).toHaveCount(0);
  await expect(page.locator('.kanban-undo')).toContainText('Removed “Review”');
  await page.getByRole('button', { name: 'Add a card to Done' }).click();
  const name = page.getByRole('textbox', { name: 'Card name' });
  await expect(name).toBeFocused();
  await name.fill('Ship it');
  await name.press('Enter');
  await expect(page.locator('[data-lane="L2"] .kanban-card-title', { hasText: 'Ship it' })).toBeVisible();
});

test('a conflict copy of a board folds into the one board every client shows', async ({ page }) => {
  await openBoard(page, true);
  await expect(page.locator('.kanban-lane-title')).toHaveText(['To do', 'Done', 'Later']);
  await expect(page.locator('[data-lane="L3"] .kanban-card-title')).toHaveText(['From the copy']);
  await expect.poll(async () => (await saves(page)).some(record => record.recordName === 'COPY' && String(record.fields.path?.value).startsWith('_Trash/'))).toBe(true);
  await expect.poll(async () => (await saves(page)).some(record => record.recordName === 'C3' && record.fields.board !== undefined)).toBe(true);
  const moved = (await saves(page)).filter(record => record.recordName === 'C3').at(-1)!;
  expect((moved.fields.board.value as { recordName: string }).recordName).not.toBe('COPY');
});

test('a card moved on another device stays on the board through later polls', async ({ page }) => {
  await openBoard(page);
  const poll = () => page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await poll();
  await page.waitForTimeout(600);
  await poll();
  await expect(page.locator('.kanban-card-title')).toHaveText(['Write brief', 'Review'], { timeout: 1000 });
  await page.evaluate(() => (window as unknown as { remoteMove(id: string, lane: string, rank: string): void }).remoteMove('C1', 'L2', 'a0'));
  await poll();
  await expect.poll(() => laneOf(page, 'Write brief')).toBe('L2');
  for (let round = 0; round < 3; round++) {
    await page.waitForTimeout(600);
    await poll();
  }
  await page.waitForTimeout(4500);
  await expect(page.locator('[data-lane="L2"] .kanban-card-title')).toHaveText(['Write brief']);
  await expect(page.locator('[data-lane="L1"] .kanban-card-title')).toHaveText(['Review']);
});

test('a board is not listed as a note in All Notes', async ({ page }) => {
  await openBoard(page);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row', { hasText: 'Work' })).toHaveCount(0);
});

test('clicking anywhere else saves and closes an open card, like Done', async ({ page }) => {
  await openBoard(page);
  await page.locator('[data-card="C1"]').click();
  const name = page.getByRole('textbox', { name: 'Card name' });
  await name.fill('Write the brief');
  await page.getByRole('textbox', { name: 'Card details' }).fill('Two pages');
  const board = (await page.locator('.kanban-board').boundingBox())!;
  await page.mouse.click(board.x + board.width - 30, board.y + board.height - 30);
  await expect(name).toHaveCount(0);
  await expect(page.locator('[data-card="C1"] .kanban-card-title')).toHaveText('Write the brief');
  await expect.poll(async () => (await saves(page)).some(record => record.recordName === 'C1' && record.fields.title?.value === 'Write the brief' && record.fields.text?.value === 'Two pages')).toBe(true);
});

test('the trash button next to Done removes the open card with Undo', async ({ page }) => {
  await openBoard(page);
  await page.locator('[data-card="C2"]').click();
  await expect(page.locator('.kanban-editor .kanban-done')).toBeVisible();
  await page.getByRole('button', { name: 'Remove card' }).click();
  await expect(page.locator('[data-card="C2"]')).toHaveCount(0);
  await expect(page.locator('.kanban-undo')).toContainText('Removed “Review”');
  await page.locator('.kanban-undo').getByRole('button', { name: 'Undo' }).click();
  await expect(page.locator('[data-card="C2"]')).toBeVisible();
});

test('right-clicking a board under Integrations removes it to the Trash', async ({ page }) => {
  await openBoard(page);
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  page.once('dialog', dialog => dialog.accept());
  await nav.getByRole('button', { name: /^Work/ }).first().click({ button: 'right' });
  await page.getByRole('menuitem', { name: 'Remove Integration…' }).click();
  await expect.poll(async () => (await saves(page)).some(record => record.recordType === 'Note' && String(record.fields.path?.value).startsWith('_Trash/'))).toBe(true);
  await expect(nav.getByRole('button', { name: /^Work/ })).toHaveCount(0);
});
