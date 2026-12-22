import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { generateKeyBetween, generateNKeysBetween } from 'fractional-indexing';
import { distanceOutside, nextArmed } from '../src/dockRemove.ts';
import {
  addLane, boardBody, boardNoteID, changedFields, deleteLane, editCard, expiredCards, freshDoc, importLegacy, isBoard, jsonString,
  mergeBodies, mergeCard, moveCard, moveLane, newCard, parseBoard, placeCards, rankBetween, renameLane, selectionCards, selectionTitles,
  settleUnranked, sourceLink, trashCard, trashRetentionMs, type Card,
} from '../src/kanban/model.ts';

type Fixtures = {
  dock: { arm: number; disarm: number };
  keyBetween: { a: string | null; b: string | null; key: string }[];
  nKeysBetween: { a: string | null; b: string | null; n: number; keys: string[] }[];
  rankFallback: { a: string | null; b: string | null; key: string }[];
  bodies: { input: string; canonical: string }[];
  merges: { local: string; remote: string; merged: string }[];
  strings: { input: string; json: string }[];
  selections: { text: string; titles: string[] }[];
  sourceLinks: { title: string; text: string }[];
  selectionRanks: { after: string | null; titles: string[]; ranks: string[] }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/kanban-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

test('selected lines become cards that link back to their note, the same as the Mac and iPhone', () => {
  for (const item of fixtures.selections) assert.deepEqual(selectionTitles(item.text), item.titles, item.text);
  for (const item of fixtures.sourceLinks) assert.equal(sourceLink(item.title), item.text, item.title);
  for (const item of fixtures.selectionRanks) {
    const cards = selectionCards('B', 'L', item.after, item.titles, 'From [[Note]]', 5);
    assert.deepEqual(cards.map(card => card.rank), item.ranks);
    assert.deepEqual(cards.map(card => card.title), item.titles);
    assert.ok(cards.every(card => card.text === 'From [[Note]]' && card.board === 'B' && card.lane === 'L' && card.rev === 1));
  }
});

test('order keys match the shared fixtures the Mac and iPhone also check', () => {
  for (const item of fixtures.keyBetween) assert.equal(generateKeyBetween(item.a, item.b), item.key);
  for (const item of fixtures.nKeysBetween) assert.deepEqual(generateNKeysBetween(item.a, item.b, item.n), item.keys);
  for (const item of fixtures.rankFallback) assert.equal(rankBetween(item.a, item.b), item.key);
});

test('board notes have one canonical text, and merges match the fixtures', () => {
  for (const item of fixtures.strings) assert.equal(jsonString(item.input), item.json);
  for (const item of fixtures.bodies) {
    assert.equal(boardBody(parseBoard(item.input)!), item.canonical);
    assert.equal(boardBody(parseBoard(item.canonical)!), item.canonical);
  }
  for (const item of fixtures.merges) assert.equal(mergeBodies(item.local, item.remote), item.merged);
});

test('the drag-off thresholds match the shared fixtures', () => {
  assert.equal(nextArmed(false, fixtures.dock.arm + 1), true);
  assert.equal(nextArmed(true, fixtures.dock.disarm + 1), true);
  assert.equal(nextArmed(true, fixtures.dock.disarm - 1), false);
  assert.equal(distanceOutside({ x: 0, y: 0 }, [{ left: 10, top: 0, right: 20, bottom: 10 }]), 10);
});

test('every client uses the same note id for one board', async () => {
  assert.equal(await boardNoteID('Work'), await boardNoteID('work'));
  assert.notEqual(await boardNoteID('Work'), await boardNoteID('Home'));
});

test('a new board is one To do lane, and older and newer markers both read as boards', () => {
  const doc = freshDoc('Work', 'LANE');
  const body = boardBody(doc);
  assert.match(body, /<!-- dear-kanban2 /);
  assert.equal(isBoard(body), true);
  assert.equal(isBoard(fixtures.bodies[0].input), true);
  assert.equal(isBoard('# Notes\n\n<!-- dear-kanban2 not json -->\n'), false);
  assert.deepEqual(parseBoard(body)?.lanes.map(lane => lane.name), ['To do']);
});

test('lane edits change only that lane and keep at least one lane', () => {
  let doc = addLane(freshDoc('Work', 'A'), 'B');
  doc = renameLane(doc, 'B', 'Done');
  assert.equal(doc.lanes.find(lane => lane.id === 'B')?.rev, 2);
  const moved = moveLane(doc, 'B', 0);
  assert.deepEqual([...moved.lanes].sort((a, b) => (a.rank < b.rank ? -1 : 1)).map(lane => lane.id), ['B', 'A']);
  assert.equal(moved.lanes.find(lane => lane.id === 'A')?.rev, 1);
  const empty = deleteLane(deleteLane(doc, 'A'), 'B', 'FRESH');
  assert.deepEqual(empty.lanes.map(lane => lane.id), ['FRESH']);
  assert.deepEqual(empty.deleted.map(tomb => tomb.id).sort(), ['A', 'B']);
});

const card = (id: string, rank: string, lane = 'A', change: Partial<Card> = {}): Card => ({ id, board: 'BOARD', lane, rank, title: 'task', text: '', rev: 1, trashed: 0, modified: 1, ...change });

test('a move writes one card and lands between its neighbours', () => {
  const doc = addLane(freshDoc('Work', 'A'), 'B');
  const cards = [card('1', 'a0'), card('2', 'a1'), card('3', 'a2')];
  const moved = moveCard(doc, cards, '3', 'A', 1, 5)!;
  assert.equal(moved.rev, 2);
  assert.ok(moved.rank > 'a0' && moved.rank < 'a1');
  assert.equal(moveCard(doc, cards, '1', 'A', 0, 5), undefined);
  const across = moveCard(doc, cards, '1', 'B', 0, 5)!;
  assert.equal(across.lane, 'B');
  assert.deepEqual(placeCards(doc, [across, cards[1], cards[2]]).get('A')?.map(item => item.id), ['2', '3']);
});

test('a card whose lane is gone shows in the first lane, and a trashed card is hidden', () => {
  const doc = freshDoc('Work', 'A');
  const placed = placeCards(doc, [card('1', 'a0', 'GONE'), card('2', 'a1', 'A', { trashed: 9 })]);
  assert.deepEqual(placed.get('A')?.map(item => item.id), ['1']);
});

test('a rename on one device and a move on another both survive', () => {
  const base = card('1', 'a0');
  const local = { ...base, lane: 'B', rank: 'a1', rev: 2 };
  const server = { ...base, title: 'renamed', rev: 2 };
  const merged = mergeCard(server, local, new Set(changedFields(base, local)));
  assert.equal(merged.lane, 'B');
  assert.equal(merged.title, 'renamed');
  assert.deepEqual(mergeCard(server, local, new Set()), server);
  assert.equal(editCard(base, { title: '  ' }, 2)?.title, undefined);
  assert.equal(editCard(base, { title: 'Write' }, 2)?.title, 'Write');
});

test('importing an older board makes records once and keeps deletions', () => {
  const doc = parseBoard(fixtures.bodies[0].input)!;
  const stale = card('GONE', '', 'L1', { rev: 2 });
  const first = importLegacy(doc, 'BOARD', new Map([['GONE', stale]]), 5)!;
  assert.deepEqual(first.cards.map(item => item.id).sort(), ['C1', 'C2', 'GONE']);
  assert.notEqual(first.cards.find(item => item.id === 'GONE')?.trashed, 0);
  assert.equal(first.doc.cards.length, 0);
  assert.equal(importLegacy(first.doc, 'BOARD', new Map(first.cards.map(item => [item.id, item])), 6), undefined);
  const newer = importLegacy(doc, 'BOARD', new Map([['C2', card('C2', 'a5', 'L1', { rev: 9, title: 'newer' })]]), 7)!;
  assert.equal(newer.cards.some(item => item.id === 'C2'), false);
});

test('an unranked record from an older client goes last, unless a tombstone removes it', () => {
  const doc = { ...freshDoc('Work', 'A'), deleted: [{ id: 'OLD', rev: 3 }] };
  const kept = card('KEPT', 'a0');
  const settled = settleUnranked(doc, card('NEW', ''), [kept], 2)!;
  assert.ok(settled.rank > kept.rank);
  assert.notEqual(settleUnranked(doc, card('OLD', '', 'A', { rev: 2 }), [], 2)?.trashed, 0);
  assert.equal(settleUnranked(doc, kept, [kept], 2), undefined);
});

test('trashed cards expire after thirty days', () => {
  const now = 10 * trashRetentionMs;
  const recent = trashCard(card('1', 'a0'), now - 1000);
  const old = trashCard(card('2', 'a1'), now - trashRetentionMs - 1);
  assert.deepEqual(expiredCards([recent, old, newCard('BOARD', 'A', null, now, '3')], now).map(item => item.id), ['2']);
});

import { KanbanStore, type CardSave, type CardWriter } from '../src/kanban/store.ts';

function writer(results: (card: Card) => CardSave = card => ({ card: { ...card, tag: `saved-${card.rev}` } })) {
  const writes: { card: Card; groups: readonly string[]; tag?: string }[][] = [];
  const removed: string[] = [];
  const api: CardWriter = {
    async save(batch) { writes.push(batch); return new Map(batch.map(write => [write.card.id, results(write.card)])); },
    async remove(ids) { removed.push(...ids); return [...ids]; },
  };
  return { api, writes, removed };
}

const settle = () => new Promise(resolve => setTimeout(resolve, 5));

test('a local move shows at once, saves one card, and survives a poll from before the save', async () => {
  let clock = 1000;
  const store = new KanbanStore(() => clock);
  const cloud = writer();
  store.connect(cloud.api);
  store.receive(new Map([['1', { ...card('1', 'a0'), tag: 'one' }], ['2', { ...card('2', 'a1'), tag: 'two' }]]));
  store.change({ ...card('1', 'a2'), rev: 2 });
  assert.equal(store.card('1')?.rank, 'a2');
  await settle();
  assert.equal(cloud.writes.length, 1);
  assert.deepEqual(cloud.writes[0].map(write => [write.card.id, write.groups, write.tag]), [['1', ['placement'], 'one']]);
  clock += 10;
  store.receive(new Map([['1', { ...card('1', 'a0'), tag: 'one' }], ['2', { ...card('2', 'a1'), tag: 'two' }]]));
  assert.equal(store.card('1')?.rank, 'a2', 'a stale poll does not undo the move');
  store.reset();
});

test('a field still waiting to save keeps the local value while other fields take the server value', () => {
  const store = new KanbanStore(() => 1);
  store.receive(new Map([['1', { ...card('1', 'a0'), tag: 'one' }]]));
  store.change({ ...card('1', 'a0'), title: 'mine', rev: 2 });
  store.receive(new Map([['1', { ...card('1', 'a0', 'B'), text: 'theirs', rev: 2, tag: 'two' }]]));
  const shown = store.card('1')!;
  assert.equal(shown.title, 'mine');
  assert.equal(shown.text, 'theirs');
  assert.equal(shown.lane, 'B');
});

test('remote cards wait while a card is dragged', () => {
  const store = new KanbanStore(() => 1);
  store.receive(new Map([['1', card('1', 'a0')]]));
  store.hold(true);
  store.receive(new Map([['1', card('1', 'a0', 'B')]]));
  assert.equal(store.card('1')?.lane, 'A');
  store.hold(false);
  assert.equal(store.card('1')?.lane, 'B');
});

test('a missing production schema keeps cards on the tab and retries later', async () => {
  let clock = 1000;
  const store = new KanbanStore(() => clock);
  const cloud = writer(() => ({ failed: 'BAD_REQUEST' }));
  store.connect(cloud.api);
  store.change(newCard('BOARD', 'A', null, clock, 'NEW'));
  await settle();
  assert.equal(cloud.writes.length, 1);
  assert.equal(store.card('NEW')?.title, 'task');
  assert.match(store.status(), /Production schema/);
  store.reset();
});

test('reconcile imports an older board once and removes cards of a board deleted for good', async () => {
  const store = new KanbanStore(() => 5);
  const cloud = writer();
  store.connect(cloud.api);
  store.receive(new Map([['ORPHAN', { ...card('ORPHAN', 'a0'), board: 'DELETED', tag: 'x' }]]));
  const doc = parseBoard(fixtures.bodies[0].input)!;
  const saved: string[] = [];
  store.reconcile([{ id: 'BOARD', body: fixtures.bodies[0].input, doc }], new Set(['BOARD']), async (_board, body) => { saved.push(body); });
  store.reconcile([{ id: 'BOARD', body: fixtures.bodies[0].input, doc }], new Set(['BOARD']), async (_board, body) => { saved.push(body); });
  assert.deepEqual(store.cards('BOARD').map(item => item.id).sort(), ['C1', 'C2']);
  assert.equal(saved.length, 1);
  assert.doesNotMatch(saved[0], /"cards"/);
  await settle();
  assert.deepEqual(cloud.removed, ['ORPHAN']);
  store.reset();
});

import { kanbanGlyphs } from '../src/kanban/glyphPaths.ts';

test('board glyphs match the shared list on the web, Mac, and iPhone', () => {
  const shared = JSON.parse(readFileSync(new URL('../../shared/kanban-glyphs.json', import.meta.url), 'utf8')) as { glyphs: { id: string; paths: string[] }[] };
  assert.deepEqual(Object.fromEntries(shared.glyphs.map(glyph => [glyph.id, glyph.paths])), kanbanGlyphs);
  const swift = readFileSync(new URL('../../Dear/Integrations/Kanban/KanbanGlyphs.swift', import.meta.url), 'utf8');
  for (const glyph of shared.glyphs) {
    assert.ok(swift.includes(`id: "${glyph.id}"`), `Missing Swift glyph ${glyph.id}`);
    for (const d of glyph.paths) assert.ok(swift.includes(`"${d}"`), `Missing Swift path for ${glyph.id}: ${d}`);
  }
});

import { boardNoteIn, mergeDocs, primaryBoardID, rehomeCards } from '../src/kanban/model.ts';

test('every client shows the same board when a folder holds two board notes', () => {
  assert.equal(primaryBoardID(['B756', 'EA53'], 'ea53'), 'EA53');
  assert.equal(primaryBoardID(['EA53', 'B756']), 'B756');
  const body = boardBody(freshDoc('Kanban', 'L1'));
  const notes = [
    { id: 'B756', folder: 'Kanban', body, partial: false },
    { id: 'EA53', folder: 'Kanban', body: '', partial: true, kind: 'kanban' },
    { id: 'OTHER', folder: 'Kanban', body: '# Notes', partial: false },
  ];
  assert.equal(boardNoteIn(notes, 'Kanban', 'EA53')?.id, 'EA53', 'the fixed board id wins even before its body loads');
  assert.equal(boardNoteIn(notes.slice(0, 1), 'Kanban/Sub', 'EA53')?.id, 'B756');
});

test('cards of an extra board note move to the primary board after its cards', () => {
  const primary = addLane(freshDoc('Kanban', 'TODO'), 'LANE');
  const copy = { ...freshDoc('Kanban (conflict copy)', 'TODO'), lanes: [{ id: 'TODO', name: 'To do', rank: 'a0', rev: 1 }, { id: 'DONE', name: 'Done', rank: 'a1', rev: 2 }] };
  const merged = mergeDocs(primary, copy);
  assert.deepEqual(merged.lanes.map(lane => lane.id).sort(), ['DONE', 'LANE', 'TODO']);
  assert.equal(merged.name, 'Kanban');
  const staying = [card('KEEP', 'a0', 'TODO')];
  const moving = [card('MOVE', 'a0', 'TODO', { board: 'COPY' }), card('LOST', 'a0', 'GONE', { board: 'COPY' })];
  const moved = rehomeCards(merged, 'BOARD', moving, staying, 9);
  assert.ok(moved.every(item => item.board === 'BOARD' && item.rev === 2));
  assert.ok(moved.find(item => item.id === 'MOVE')!.rank > 'a0');
  assert.equal(moved.find(item => item.id === 'LOST')!.lane, sortedFirst(merged));
  assert.deepEqual(changedFields(moving[0], moved.find(item => item.id === 'MOVE')!), ['placement']);
});

function sortedFirst(doc: ReturnType<typeof freshDoc>) {
  return [...doc.lanes].sort((a, b) => (a.rank < b.rank ? -1 : a.rank > b.rank ? 1 : a.id < b.id ? -1 : 1))[0].id;
}

import { isKanbanFolder, kanbanRoots } from '../src/kanban/model.ts';

test('a board note in the Trash does not make the Trash a board folder', () => {
  const body = boardBody(freshDoc('Kanban', 'L1'));
  const notes = [
    { id: 'MAIN', path: 'Kanban/Kanban.md', folder: 'Kanban', body },
    { id: 'COPY', path: '_Trash/Kanban (conflict copy).md', folder: '_Trash', body },
  ];
  assert.deepEqual(kanbanRoots(notes), ['Kanban']);
  assert.equal(isKanbanFolder('_Trash', notes), false);
  assert.equal(isKanbanFolder('Kanban', notes), true);
  assert.equal(boardNoteIn(notes, '_Trash'), undefined);
});

import { isBoardListing } from '../src/kanban/model.ts';

test('a board note stays out of All Notes, even before its body loads', () => {
  assert.equal(isBoardListing({ body: boardBody(freshDoc('Work')) }), true);
  assert.equal(isBoardListing({ body: fixtures.bodies[0].input }), true);
  assert.equal(isBoardListing({ body: '', partial: true, kind: 'kanban' }), true);
  assert.equal(isBoardListing({ body: '# Groceries\n\n- eggs' }), false);
});
