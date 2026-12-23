import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { fetchNotes, emptySnapshot, refusesOptionalType, type Database } from '../src/cloud.ts';
import { nodeFields, nodeFromFields, noteKind, noteRecordTypes } from '../src/cloudSchema.ts';
import {
  addChildNode, addSiblingNode, canReparent, changedFields, cleanColor, deleteSubtree, expiredNodes, isMapListing, isMindMapFolder,
  layoutMap, layoutSpec, mapBody, mapNoteID, mapNoteIn, mergeNode, MindMapHistory, mindMapRoots, navigateMap, palette, parseMap,
  renameMap, renameNode, reparentNode, rootID, seedNodes, starterNodeID, toggleCollapsed, trashNode, trashRetentionMs, type MapNode,
} from '../src/mindmap/model.ts';
import { MindMapStore, type NodeSave, type NodeWriter } from '../src/mindmap/store.ts';

type Input = { id: string; parent: string; rank: string; title: string; collapsed?: boolean; color?: string; trashed?: number };
type Fixtures = {
  layout: typeof layoutSpec;
  palette: string[];
  noteIDs: { folder: string; id: string }[];
  starterIDs: { board: string; key: string; id: string }[];
  starter: { board: string; nodes: Required<Input>[] };
  colors: { input: string; clean: string }[];
  bodies: { input: string; canonical: string }[];
  notMaps: string[];
  layouts: { name: string; title: string; nodes: Input[]; expected: unknown }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/mindmap-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const node = (input: Input): MapNode => ({ board: 'B', rev: 1, modified: 0, collapsed: false, color: '', trashed: 0, ...input });

test('layout constants and the branch palette match the shared fixtures', () => {
  assert.deepEqual(layoutSpec, fixtures.layout);
  assert.deepEqual([...palette], fixtures.palette);
});

test('every client uses the same note id for one map and the same ids for its starter nodes', async () => {
  for (const item of fixtures.noteIDs) assert.equal(await mapNoteID(item.folder), item.id, item.folder);
  for (const item of fixtures.starterIDs) assert.equal(await starterNodeID(item.board, item.key), item.id, item.key);
});

test('a new map starts with the shared starter tree', async () => {
  const seeded = await seedNodes(fixtures.starter.board, 0);
  assert.deepEqual(seeded.map(item => ({ id: item.id, parent: item.parent, rank: item.rank, title: item.title, collapsed: item.collapsed, color: item.color, trashed: item.trashed })), fixtures.starter.nodes);
  assert.ok(seeded.every(item => item.board === fixtures.starter.board));
});

test('colors and map notes have one canonical text', () => {
  for (const item of fixtures.colors) assert.equal(cleanColor(item.input), item.clean, item.input);
  for (const item of fixtures.bodies) {
    const doc = parseMap(item.input);
    assert.ok(doc, item.input);
    assert.equal(mapBody(doc), item.canonical);
  }
  for (const body of fixtures.notMaps) assert.equal(parseMap(body), undefined, body);
});

test('the tidy-tree layout matches the shared fixtures exactly', () => {
  for (const item of fixtures.layouts) assert.deepEqual(layoutMap(item.title, item.nodes.map(node)), item.expected, item.name);
});

test('renaming rewrites only the heading, and map notes stay out of the notes list', () => {
  const body = mapBody({ name: 'Plans', version: 1 });
  assert.equal(renameMap(body, '  Trips  '), '# Trips\n\n<!-- dear-mindmap {"v":1} -->\n');
  assert.equal(renameMap(body, 'Plans'), undefined);
  assert.equal(renameMap('# Not a map', 'Trips'), undefined);
  assert.equal(isMapListing({ body }), true);
  assert.equal(isMapListing({ body: '', kind: 'mindmap' }), true);
  assert.equal(isMapListing({ body: '# Note' }), false);
  assert.equal(noteKind('Plans/Mind Map.md', body), 'mindmap');
});

test('a map folder is found by its note, a trashed map is not, and the folder id wins', () => {
  const body = mapBody({ name: 'Plans', version: 1 });
  const notes = [
    { id: 'BBB', folder: 'Plans', path: 'Plans/Mind Map.md', body },
    { id: 'AAA', folder: 'Plans', path: 'Plans/Copy.md', body },
    { id: 'CCC', folder: '_Trash/Old', path: '_Trash/Old/Mind Map.md', body },
    { id: 'DDD', folder: 'Notes', path: 'Notes/A.md', body: '# A' },
  ];
  assert.deepEqual(mindMapRoots(notes), ['Plans']);
  assert.equal(isMindMapFolder('Plans', notes), true);
  assert.equal(isMindMapFolder('Notes', notes), false);
  assert.equal(isMindMapFolder('_Trash/Old', notes), false);
  assert.equal(mapNoteIn(notes, 'Plans', 'bbb')?.id, 'BBB');
  assert.equal(mapNoteIn(notes, 'Plans')?.id, 'AAA');
});

test('node records round-trip through CloudKit fields', () => {
  const item: MapNode = { id: 'N1', board: 'BOARD', parent: 'P', rank: 'a0', title: 'Goals', collapsed: true, color: '#12AB9F', rev: 3, trashed: 0, modified: 42 };
  const fields = nodeFields(item);
  assert.deepEqual(fields.board, { value: { recordName: 'BOARD', zoneID: { zoneName: 'Notes' }, action: 'NONE' }, type: 'REFERENCE' });
  assert.deepEqual(fields.collapsed, { value: 1, type: 'INT64' });
  const back = nodeFromFields('N1', fields as never, 'tag');
  assert.deepEqual(back, { ...item, tag: 'tag' });
  assert.deepEqual(Object.keys(nodeFields(item, ['collapsed'])).sort(), ['board', 'collapsed', 'modified', 'rev']);
  assert.equal(nodeFromFields('N2', { title: { value: 'x' } }), undefined, 'a node without a board is not drawn');
  assert.equal(nodeFromFields('N3', { board: { value: { recordName: 'b' } }, color: { value: 'red' }, rank: { value: '!!' } })?.color, '');
  assert.ok(noteRecordTypes.includes('MindMapNode'));
});

test('folding, merging, and expiry keep the fields another device changed', () => {
  const base = node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' });
  const folded = toggleCollapsed(base, 10);
  assert.deepEqual(changedFields(base, folded), ['collapsed']);
  const server = { ...base, title: 'Renamed', rev: 2 };
  const merged = mergeNode(server, folded, new Set(['collapsed']));
  assert.equal(merged.title, 'Renamed');
  assert.equal(merged.collapsed, true);
  const old = { ...base, trashed: 1 };
  assert.deepEqual(expiredNodes([old, base], 1 + trashRetentionMs + 1).map(item => item.id), ['A']);
});

function memoryWriter(failWith = '') {
  const saved = new Map<string, MapNode>();
  const removed: string[] = [];
  let calls = 0;
  const writer: NodeWriter = {
    async save(writes) {
      calls++;
      const results = new Map<string, NodeSave>();
      for (const write of writes) {
        if (failWith) { results.set(write.node.id, { failed: failWith }); continue; }
        saved.set(write.node.id, write.node);
        results.set(write.node.id, { node: { ...write.node, tag: `t${calls}` } });
      }
      return results;
    },
    async remove(ids) { removed.push(...ids); return [...ids]; },
  };
  return { writer, saved, removed, calls: () => calls };
}

const settle = () => new Promise(resolve => setTimeout(resolve, 5));

test('the store shows a fold at once and saves it in the background', async () => {
  const store = new MindMapStore();
  const memory = memoryWriter();
  const item = { ...node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }), board: 'BOARD' };
  store.receive(new Map([['A', item]]));
  store.connect(memory.writer);
  store.toggle('A');
  assert.equal(store.node('A')?.collapsed, true);
  await settle();
  assert.equal(memory.saved.get('A')?.collapsed, true);
  store.receive(new Map([['A', item]]));
  assert.equal(store.node('A')?.collapsed, true, 'an older read does not undo a save it has not seen');
  assert.equal(store.nodes('board').length, 1);
});

test('a missing record type holds node saves and says why', async () => {
  const store = new MindMapStore();
  const memory = memoryWriter('BAD_REQUEST');
  store.connect(memory.writer);
  store.change(node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }));
  await settle();
  assert.match(store.status(), /CloudKit Production schema/);
  assert.equal(store.node('A')?.title, 'Plan', 'the change stays on this tab');
  assert.equal(memory.calls(), 1);
  store.reset();
});

test('nodes of a map deleted for good, and nodes trashed long ago, are deleted', async () => {
  let now = 1_000;
  const store = new MindMapStore(() => now);
  const memory = memoryWriter();
  store.connect(memory.writer);
  store.receive(new Map([
    ['KEEP', { ...node({ id: 'KEEP', parent: '', rank: 'a0', title: 'x' }), board: 'LIVE' }],
    ['GONE', { ...node({ id: 'GONE', parent: '', rank: 'a0', title: 'x' }), board: 'DELETED' }],
    ['OLD', { ...node({ id: 'OLD', parent: '', rank: 'a1', title: 'x', trashed: 1 }), board: 'LIVE' }],
  ]));
  now += trashRetentionMs + 10;
  store.reconcile(new Set(['live']));
  await settle();
  assert.deepEqual(memory.removed.sort(), ['GONE', 'OLD']);
  assert.deepEqual([...store.getSnapshot().keys()], ['KEEP']);
});

test('a zone read refused for the new record type is read again without it', async () => {
  assert.equal(refusesOptionalType({ serverErrorCode: 'BAD_REQUEST', reason: 'Did not find record type: MindMapNode' }), true);
  assert.equal(refusesOptionalType({ serverErrorCode: 'BAD_REQUEST', reason: 'Bad desiredKeys' }), false);
  assert.equal(refusesOptionalType({ serverErrorCode: 'INTERNAL_ERROR', reason: 'MindMapNode' }), false);
  const asked: string[][] = [];
  const db: Database = { async fetchRecordZoneChanges([options]) {
    asked.push(options.desiredRecordTypes);
    if (options.desiredRecordTypes.includes('MindMapNode')) throw { serverErrorCode: 'BAD_REQUEST', reason: 'Did not find record type: MindMapNode' };
    return { zones: [{ records: [{ recordName: 'N', recordType: 'Note', fields: { path: { value: 'A.md' }, body: { value: '# A' }, modified: { value: 1 }, pinned: { value: 0 } } }], syncToken: 'done' }] };
  } };
  const snap = await fetchNotes(db, emptySnapshot(), new AbortController().signal);
  assert.equal(snap.notes.size, 1);
  assert.equal(asked.length, 2);
  assert.ok(!asked[1].includes('MindMapNode'));
});

test('adding child and sibling nodes ranks them in place and unfolds a collapsed parent', () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'Alpha', collapsed: true });
  const b = node({ id: 'B', parent: '', rank: 'a1', title: 'Beta' });
  const { node: child, unfolded } = addChildNode('B', [a, b], 'A', 100, 'Child', 'C');
  assert.equal(child.parent, 'A');
  assert.equal(child.title, 'Child');
  assert.equal(unfolded?.collapsed, false);
  const sib = addSiblingNode('B', [a, b], 'A', 101, 'Middle', 'M');
  assert.equal(sib.parent, '');
  assert.ok(sib.rank > a.rank && sib.rank < b.rank, 'sibling is ranked between A and B');
  const fromRoot = addSiblingNode('B', [a, b], rootID, 102, 'Main', 'N');
  assert.equal(fromRoot.parent, '');
  assert.ok(fromRoot.rank > b.rank);
});

test('renaming, reparenting, cycle prevention, and subtree deletion', () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'Alpha' });
  const b = node({ id: 'B', parent: 'A', rank: 'a0', title: 'Beta' });
  const c = node({ id: 'C', parent: 'B', rank: 'a0', title: 'Gamma' });
  const d = node({ id: 'D', parent: '', rank: 'a1', title: 'Delta' });
  const all = [a, b, c, d];

  assert.equal(renameNode(a, '  New Alpha  ', 10)?.title, 'New Alpha');
  assert.equal(renameNode(a, 'Alpha', 10), undefined);
  assert.equal(renameNode(a, '   ', 10), undefined);

  // Cycle prevention
  assert.equal(canReparent(all, 'A', 'A'), false, 'cannot reparent onto self');
  assert.equal(canReparent(all, 'A', 'B'), false, 'cannot reparent onto child');
  assert.equal(canReparent(all, 'A', 'C'), false, 'cannot reparent onto grandchild');
  assert.equal(canReparent(all, rootID, 'D'), false, 'cannot reparent root');
  assert.equal(canReparent(all, 'B', 'A'), false, 'cannot reparent onto current parent');
  assert.equal(canReparent(all, 'A', 'D'), true);
  assert.equal(canReparent(all, 'B', rootID), true);

  const moved = reparentNode(all, 'A', 'D', 20);
  assert.equal(moved?.parent, 'D');
  assert.equal(reparentNode(all, 'A', 'C', 20), undefined);

  const trashed = deleteSubtree(all, 'A', 30);
  assert.deepEqual(trashed.map(item => item.id).sort(), ['A', 'B', 'C']);
  assert.ok(trashed.every(item => item.trashed === 30));
  assert.deepEqual(deleteSubtree(all, rootID, 30), []);
});

test('arrow navigation moves through the visible tree', () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'Right 1' });
  const a1 = node({ id: 'A1', parent: 'A', rank: 'a0', title: 'Child 1' });
  const b = node({ id: 'B', parent: '', rank: 'a1', title: 'Right 2' });
  const c = node({ id: 'C', parent: '', rank: 'a2', title: 'Left 1' });
  const layout = layoutMap('Root', [a, a1, b, c]);

  assert.equal(navigateMap(layout, rootID, 'right'), 'A');
  assert.equal(navigateMap(layout, rootID, 'left'), 'C');
  assert.equal(navigateMap(layout, 'A', 'right'), 'A1');
  assert.equal(navigateMap(layout, 'A1', 'left'), 'A');
  assert.equal(navigateMap(layout, 'A', 'left'), rootID);
  assert.equal(navigateMap(layout, 'A', 'down'), 'B');
  assert.equal(navigateMap(layout, 'B', 'up'), 'A');
  assert.equal(navigateMap(layout, 'C', 'right'), rootID);
});

test('undo and redo restore snapshots and advance revisions in the store', async () => {
  const store = new MindMapStore();
  const memory = memoryWriter();
  store.connect(memory.writer);
  const history = new MindMapHistory();
  const base = { ...node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }), board: 'BOARD' };
  store.receive(new Map([['A', base]]));

  const renamed = renameNode(base, 'Goals', 10)!;
  history.push({ before: [base], after: [renamed], selectBefore: 'A', selectAfter: 'A' });
  store.change(renamed);
  assert.equal(store.node('A')?.title, 'Goals');

  const undoEntry = history.popUndo()!;
  store.applySnapshots(undoEntry.before);
  assert.equal(store.node('A')?.title, 'Plan');
  assert.ok((store.node('A')?.rev ?? 0) > renamed.rev);

  const redoEntry = history.popRedo()!;
  store.applySnapshots(redoEntry.after);
  assert.equal(store.node('A')?.title, 'Goals');
  await settle();
  assert.equal(memory.saved.get('A')?.title, 'Goals');

  // Undoing a create trashes the created node
  const created = { ...node({ id: 'NEW', parent: 'A', rank: 'a0', title: 'Idea' }), board: 'BOARD' };
  history.push({ before: [trashNode(created, 20)], after: [created], selectBefore: 'A', selectAfter: 'NEW' });
  store.change(created);
  assert.equal(store.node('NEW')?.trashed, 0);
  store.applySnapshots(history.popUndo()!.before);
  assert.ok((store.node('NEW')?.trashed ?? 0) > 0);
});
