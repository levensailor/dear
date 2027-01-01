import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { fetchNotes, emptySnapshot, refusesOptionalType, type Database } from '../src/cloud.ts';
import { nodeFields, nodeFromFields, noteKind, noteRecordTypes } from '../src/cloudSchema.ts';
import {
  addChildNode, addSiblingAboveNode, addSiblingNode, canReparent, childrenOf, clickSelection, deleteNodes, deleteSingleNode, focusNodes, foldNodes,
  insertParentNode, reorderNode, shiftNode, changedFields, cleanColor, deleteSubtree, expiredNodes, isMapListing, isMindMapFolder,
  layoutMap, layoutSpec, mapBody, mapNoteID, mapNoteIn, mergeNode, MindMapHistory, mindMapRoots, navigateMap, palette, parseMap,
  renameMap, renameNode, reparentNode, rootID, seedNodes, starterNodeID, toggleCollapsed, trashNode, trashRetentionMs, type MapNode,
  addMainNode, detachNode, isFloating, mainNodeGap, moveNode, nodeSlot, resetPositions, edgeScrollMargin, edgeScrollSpeed, revealPadding, minZoom,
  edgeScroll, revealRect, moveRoot, dragSet, dragPreview, nodeBounds, type Bounds, type Viewport,
} from '../src/mindmap/model.ts';
import { MindMapStore, type NodeSave, type NodeWriter } from '../src/mindmap/store.ts';

type Input = { id: string; parent: string; rank: string; title: string; collapsed?: boolean; color?: string; trashed?: number; dx?: number; dy?: number; floating?: boolean };
type Fixtures = {
  layout: typeof layoutSpec;
  position: { mainNodeGap: number; edgeScrollMargin: number; edgeScrollSpeed: number; revealPadding: number; minZoom: number };
  edgeScroll: { x: number; y: number; width: number; height: number; expected: { dx: number; dy: number } }[];
  reveal: { name: string; rect: Bounds; view: Viewport; width: number; height: number; expected: Viewport }[];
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
  assert.deepEqual({ mainNodeGap, edgeScrollMargin, edgeScrollSpeed, revealPadding, minZoom }, fixtures.position);
});

const near = (actual: number, expected: number, label: string) => assert.ok(Math.abs(actual - expected) < 1e-9, `${label}: ${actual} != ${expected}`);

test('a drag near the edge scrolls the view with the shared curve', () => {
  for (const item of fixtures.edgeScroll) {
    const got = edgeScroll(item.x, item.y, item.width, item.height);
    near(got.dx, item.expected.dx, `dx at ${item.x},${item.y}`);
    near(got.dy, item.expected.dy, `dy at ${item.x},${item.y}`);
  }
});

test('revealing a node pans just enough, and zooms out only when it cannot fit', () => {
  for (const item of fixtures.reveal) {
    const got = revealRect(item.rect, item.view, item.width, item.height);
    near(got.x, item.expected.x, `${item.name} x`);
    near(got.y, item.expected.y, `${item.name} y`);
    near(got.zoom, item.expected.zoom, `${item.name} zoom`);
  }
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

test('an offset and a main node round-trip through CloudKit fields, and an old record lays out automatically', () => {
  const moved: MapNode = { id: 'N1', board: 'BOARD', parent: 'P', rank: 'a0', title: 'Goals', collapsed: false, color: '', rev: 3, trashed: 0, modified: 42, dx: 36.5, dy: -80 };
  const fields = nodeFields(moved);
  assert.deepEqual(fields.offsetX, { value: 36.5, type: 'DOUBLE' });
  assert.deepEqual(fields.offsetY, { value: -80, type: 'DOUBLE' });
  assert.deepEqual(fields.floating, { value: 0, type: 'INT64' });
  assert.deepEqual(nodeFromFields('N1', fields as never, 'tag'), { ...moved, tag: 'tag' });
  const main: MapNode = { ...moved, id: 'N2', parent: '', dx: 0, dy: 240, floating: true };
  const { dx: _dx, ...mainBack } = main;
  assert.deepEqual(nodeFromFields('N2', nodeFields(main) as never), mainBack, 'a zero offset is left out like an automatic one');
  assert.deepEqual(Object.keys(nodeFields(moved, ['position'])).sort(), ['board', 'floating', 'modified', 'offsetX', 'offsetY', 'rev']);
  const old = nodeFromFields('OLD', { board: { value: { recordName: 'b' } }, parent: { value: '' }, rank: { value: 'a0' }, title: { value: 'Old' }, collapsed: { value: 0 }, color: { value: '' }, rev: { value: 1 }, trashed: { value: 0 }, modified: { value: 5 } })!;
  assert.deepEqual(old, { id: 'OLD', board: 'B', parent: '', rank: 'a0', title: 'Old', collapsed: false, color: '', rev: 1, trashed: 0, modified: 5 });
  const wrapped = nodeFromFields('WRAP', { board: { value: { recordName: 'b' } }, parent: { value: '' }, rank: { value: 'a0' }, title: { value: '  **Goals**\nfor 2027  ' }, collapsed: { value: 0 }, color: { value: '' }, rev: { value: 1 }, trashed: { value: 0 }, modified: { value: 5 } })!;
  assert.equal(wrapped.title, '**Goals**\nfor 2027');
  assert.equal(layoutMap('Map', [old]).nodes[1].x, nodeSlot([old], layoutMap('Map', [old]), 'OLD')!.x, 'no offset means the automatic slot');
});

test('a new node with an automatic position sends no position fields, so maps keep saving before the schema is deployed', () => {
  const plain = node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' });
  assert.deepEqual(changedFields(undefined, plain), ['placement', 'title', 'collapsed', 'color', 'trashed']);
  assert.ok(changedFields(undefined, { ...plain, floating: true, dy: 200 }).includes('position'));
  const moved = moveNode([plain], layoutMap('Map', [plain]), 'A', 300, 100, 9)!;
  assert.deepEqual(changedFields(plain, moved), ['position']);
  const server = { ...plain, title: 'Renamed', rev: 2 };
  const merged = mergeNode(server, moved, new Set(['position']));
  assert.equal(merged.title, 'Renamed');
  assert.equal(merged.dx, moved.dx);
  assert.equal(merged.dy, moved.dy);
});

test('a node drops exactly where it is let go, even next to its slot, and its subtree keeps its place relative to it', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }), node({ id: 'A1', parent: 'A', rank: 'a0', title: 'Step' }),
    node({ id: 'A1a', parent: 'A1', rank: 'a0', title: 'Detail' }),
  ];
  const layout = layoutMap('Map', nodes);
  const slot = nodeSlot(nodes, layout, 'A1')!;
  const childBefore = layout.nodes.find(item => item.id === 'A1a')!;
  const far = moveNode(nodes, layout, 'A1', slot.x + 120, slot.y + 90, 5)!;
  assert.deepEqual([far.dx, far.dy, far.rev], [120, 90, 2]);
  const placed = [nodes[0], far, nodes[2]];
  const drawn = layoutMap('Map', placed);
  const moved = drawn.nodes.find(item => item.id === 'A1')!;
  const child = drawn.nodes.find(item => item.id === 'A1a')!;
  assert.deepEqual([moved.x, moved.y], [slot.x + 120, slot.y + 90], 'the branch is drawn to the new position');
  assert.deepEqual([child.x - childBefore.x, child.y - childBefore.y], [120, 90], 'the subtree moves with it');
  const close = moveNode(nodes, layout, 'A1', slot.x + 10, slot.y - 12, 6)!;
  assert.deepEqual([close.dx, close.dy], [10, -12], 'a drop next to the slot does not snap back');
  assert.equal(moveNode(nodes, layout, 'A1', slot.x, slot.y, 6), undefined, 'a drop on its own spot changes nothing');
  assert.equal(moveNode(nodes, layout, rootID, 10, 10, 6), undefined, 'the map name moves with moveRoot instead');
});

test('dragging the map name moves its branches, keeps main nodes of their own in place, and is one undo step', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'Plan', dx: 5 }), node({ id: 'A1', parent: 'A', rank: 'a0', title: 'Step' }),
    node({ id: 'M', parent: '', rank: 'a1', title: 'Side', floating: true, dx: 100, dy: 300 }), node({ id: 'M1', parent: 'M', rank: 'a0', title: 'Under' }),
  ];
  const layout = layoutMap('Map', nodes);
  assert.deepEqual([...dragSet(layout, rootID)].sort(), ['A', 'A1', rootID].sort(), 'main nodes of their own stay put');
  assert.deepEqual([...dragSet(layout, 'M')].sort(), ['M', 'M1']);
  const preview = dragPreview(layout, rootID, 40, -20);
  const at = (l: typeof layout, id: string) => l.nodes.find(item => item.id === id)!;
  assert.deepEqual([at(preview, 'A1').x - at(layout, 'A1').x, at(preview, 'A1').y - at(layout, 'A1').y], [40, -20]);
  assert.deepEqual([at(preview, 'M1').x, at(preview, 'M1').y], [at(layout, 'M1').x, at(layout, 'M1').y]);

  const result = moveRoot(nodes, 40.4, -19.6, 8);
  assert.deepEqual([result.dx, result.dy], [40, -20]);
  assert.deepEqual(result.nodes.map(item => [item.id, item.dx, item.dy, item.floating, item.rev]), [['M', 60, 320, true, 2]]);
  const after = layoutMap('Map', nodes.map(item => result.nodes.find(next => next.id === item.id) ?? item));
  const onScreen = (id: string) => [at(after, id).x + result.dx, at(after, id).y + result.dy];
  assert.deepEqual(onScreen('M1'), [at(layout, 'M1').x, at(layout, 'M1').y], 'with the view shifted, the main node stays where it was');
  assert.deepEqual(onScreen('A1'), [at(layout, 'A1').x + 40, at(layout, 'A1').y - 20], 'and the branches land where they were dropped');
  assert.deepEqual(moveRoot(nodes, 0.4, -0.2, 8), { nodes: [], dx: 0, dy: 0 });

  const history = new MindMapHistory();
  history.push({ before: [nodes[2]], after: result.nodes, selectBefore: rootID, selectAfter: rootID });
  assert.deepEqual(history.popUndo()!.before, [nodes[2]]);
});

test('the frames to reveal cover the new node and its parent', () => {
  const nodes = [node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }), node({ id: 'A1', parent: 'A', rank: 'a0', title: 'Step' })];
  const layout = layoutMap('Map', nodes);
  const parent = layout.nodes.find(item => item.id === 'A')!;
  const child = layout.nodes.find(item => item.id === 'A1')!;
  assert.deepEqual(nodeBounds(layout, ['A1', 'A']), {
    minX: parent.x - parent.width / 2, minY: Math.min(parent.y, child.y) - parent.height / 2,
    maxX: child.x + child.width / 2, maxY: Math.max(parent.y, child.y) + child.height / 2,
  });
  assert.equal(nodeBounds(layout, ['missing']), undefined);
});

test('Option-Command-R resets offsets and leaves main nodes where they are', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'Plan', dx: 20, dy: 40 }),
    node({ id: 'B', parent: '', rank: 'a1', title: 'Auto' }),
    node({ id: 'M', parent: '', rank: 'a2', title: 'Main', floating: true, dy: 200 }),
  ];
  const reset = resetPositions(nodes, ['A', 'B', 'M'], 7);
  assert.deepEqual(reset.map(item => item.id), ['A']);
  assert.equal(reset[0].dx, undefined);
  assert.equal(reset[0].rev, 2);
});

test('Shift-Return adds a main node below the map, and layout, fit, and export bounds include every main node', () => {
  const nodes = [node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' })];
  const layout = layoutMap('Map', nodes);
  const main = addMainNode('B', nodes, layout, 3, 'Idea', 'M');
  assert.equal(main.parent, '');
  assert.equal(main.floating, true);
  assert.equal(main.dy, Math.round(layout.bounds.maxY + mainNodeGap + layoutSpec.rootHeight / 2));
  const next = layoutMap('Map', [...nodes, main]);
  const drawn = next.nodes.find(item => item.id === 'M')!;
  assert.deepEqual([drawn.depth, drawn.side, drawn.parent, drawn.height], [0, 0, '', layoutSpec.rootHeight]);
  assert.ok(next.bounds.maxY >= drawn.y + drawn.height / 2);
  assert.equal(next.nodes[0].children, 1, 'a main node is not a branch of the map name');
  assert.ok(isFloating([...nodes, main], 'M'));
  const child = addChildNode('B', [...nodes, main], 'M', 4, 'Under', 'M1').node;
  const withChild = layoutMap('Map', [...nodes, main, child]);
  assert.equal(withChild.nodes.find(item => item.id === 'M1')!.parent, 'M');
  assert.deepEqual(childrenOf([...nodes, main, child], rootID).map(item => item.id), ['A']);
});

test('arrow keys move between main nodes and into their branches', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }),
    node({ id: 'M', parent: '', rank: 'a1', title: 'Main', floating: true, dy: 300 }),
    node({ id: 'M1', parent: 'M', rank: 'a0', title: 'Under' }),
  ];
  const layout = layoutMap('Map', nodes);
  assert.equal(navigateMap(layout, rootID, 'down'), 'M');
  assert.equal(navigateMap(layout, 'M', 'up'), rootID);
  assert.equal(navigateMap(layout, 'M', 'right'), 'M1');
  assert.equal(navigateMap(layout, 'M1', 'left'), 'M');
  assert.equal(navigateMap(layout, 'M', 'down'), undefined);
});

test('detach makes a subtree its own main node in place, and undo puts it back', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }),
    node({ id: 'A1', parent: 'A', rank: 'a0', title: 'Step', dx: 15 }),
    node({ id: 'A1a', parent: 'A1', rank: 'a0', title: 'Detail' }),
  ];
  const layout = layoutMap('Map', nodes);
  const at = layout.nodes.find(item => item.id === 'A1')!;
  const detached = detachNode(nodes, 'A1', at.x, at.y, 9)!;
  assert.equal(detached.parent, '');
  assert.equal(detached.floating, true);
  assert.deepEqual([detached.dx ?? 0, detached.dy ?? 0], [Math.round(at.x), Math.round(at.y)]);
  const after = [nodes[0], detached, nodes[2]];
  const drawn = layoutMap('Map', after);
  assert.equal(drawn.nodes.find(item => item.id === 'A1a')!.parent, 'A1', 'the subtree comes along');
  assert.equal(drawn.nodes.find(item => item.id === 'A1')!.depth, 0);
  assert.equal(detachNode(after, 'A1', 0, 0, 10), undefined, 'a main node is already detached');

  const store = new MindMapStore(() => 50);
  store.receive(new Map(nodes.map(item => [item.id, item])));
  const history = new MindMapHistory();
  history.push({ before: [store.node('A1')!], after: [detached], selectBefore: 'A1', selectAfter: 'A1' });
  store.change(detached);
  assert.equal(store.node('A1')?.floating, true);
  store.applySnapshots(history.popUndo()!.before);
  const undone = store.node('A1')!;
  assert.equal(undone.parent, 'A');
  assert.equal(undone.floating, undefined);
  assert.equal(undone.dx, 15);
  store.applySnapshots(history.popRedo()!.after);
  assert.equal(store.node('A1')?.floating, true);
});

test('reconnecting a node clears its offset, attaches a main node, and Option or Command keeps its color', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'Plan' }),
    node({ id: 'B', parent: '', rank: 'a1', title: 'Other' }),
    node({ id: 'A1', parent: 'A', rank: 'a0', title: 'Step', dx: 40, dy: 10 }),
    node({ id: 'M', parent: '', rank: 'a2', title: 'Main', floating: true, dy: 300 }),
  ];
  const moved = reparentNode(nodes, 'A1', 'B', 5)!;
  assert.deepEqual([moved.parent, moved.dx, moved.dy, moved.color], ['B', undefined, undefined, '']);
  const kept = reparentNode(nodes, 'A1', 'B', 5, '#E8590C')!;
  assert.equal(kept.color, '#E8590C', 'the node keeps the color it showed');
  assert.ok(canReparent(nodes, 'M', rootID), 'a main node can join the map name');
  const attached = reparentNode(nodes, 'M', rootID, 6)!;
  assert.deepEqual([attached.parent, attached.floating, attached.dy], ['', undefined, undefined]);
  assert.equal(canReparent(nodes, 'A', rootID), false);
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

test('a click outside every node clears the selection, and a click on a node selects it', () => {
  assert.deepEqual(clickSelection(['A', 'B'], null, false), []);
  assert.deepEqual(clickSelection(['A'], null, true), []);
  assert.deepEqual(clickSelection([], 'A', false), ['A']);
  assert.deepEqual(clickSelection(['A', 'B'], 'C', false), ['C']);
  assert.deepEqual(clickSelection(['A'], 'B', true), ['A', 'B']);
  assert.deepEqual(clickSelection(['A', 'B'], 'A', true), ['B']);
  assert.deepEqual(clickSelection(['A'], 'A', true), ['A']);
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

const order = (nodes: readonly MapNode[], parent: string) => childrenOf(nodes, parent).map(item => item.id);
const withChanges = (nodes: readonly MapNode[], changed: readonly MapNode[]) => {
  const next = new Map(nodes.map(item => [item.id, item]));
  for (const item of changed) next.set(item.id, item);
  return [...next.values()];
};

test('Option-Return adds a sibling above, and Option-Tab inserts a new parent in the node\'s place', () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'Alpha' });
  const a1 = node({ id: 'A1', parent: 'A', rank: 'a0', title: 'One' });
  const a2 = node({ id: 'A2', parent: 'A', rank: 'a1', title: 'Two' });
  const all = [a, a1, a2];
  const above = addSiblingAboveNode('B', all, 'A2', 10, 'Between', 'M');
  assert.equal(above.parent, 'A');
  assert.deepEqual(order([...all, above], 'A'), ['A1', 'M', 'A2']);
  const first = addSiblingAboveNode('B', all, 'A1', 10, 'First', 'F');
  assert.deepEqual(order([...all, first], 'A'), ['F', 'A1', 'A2']);

  const inserted = insertParentNode('B', all, 'A2', 20, 'Group', 'G')!;
  assert.equal(inserted.node.parent, 'A');
  assert.equal(inserted.moved.parent, 'G');
  assert.equal(inserted.moved.rev, a2.rev + 1);
  const after = withChanges(all, [inserted.node, inserted.moved]);
  assert.deepEqual(order(after, 'A'), ['A1', 'G']);
  assert.deepEqual(order(after, 'G'), ['A2']);
  assert.equal(insertParentNode('B', all, rootID, 20), undefined);
});

test('Command-Up and Down reorder among siblings with fractional ranks, keeping a main branch on its side', () => {
  const kids = ['C1', 'C2', 'C3'].map((id, index) => node({ id, parent: 'P', rank: `a${index}`, title: id }));
  const p = node({ id: 'P', parent: '', rank: 'a0', title: 'Parent' });
  const all = [p, ...kids];
  const up = reorderNode(all, 'C3', -1, 10)!;
  assert.deepEqual(order(withChanges(all, [up]), 'P'), ['C1', 'C3', 'C2']);
  const down = reorderNode(all, 'C1', 1, 10)!;
  assert.deepEqual(order(withChanges(all, [down]), 'P'), ['C2', 'C1', 'C3']);
  assert.equal(reorderNode(all, 'C1', -1, 10), undefined);
  assert.equal(reorderNode(all, 'C3', 1, 10), undefined);

  const mains = ['R1', 'R2', 'L1', 'L2'].map((id, index) => node({ id, parent: '', rank: `a${index}`, title: id }));
  assert.equal(reorderNode(mains, 'R2', 1, 10), undefined, 'the last right branch does not cross to the left');
  assert.equal(reorderNode(mains, 'L1', -1, 10), undefined, 'the first left branch does not cross to the right');
  const swapped = reorderNode(mains, 'L2', -1, 10)!;
  assert.deepEqual(order(withChanges(mains, [swapped]), ''), ['R1', 'R2', 'L2', 'L1']);
});

test('Command-Left and Right cross the root, promote, and demote', () => {
  const mains = ['R1', 'R2', 'L1', 'L2'].map((id, index) => node({ id, parent: '', rank: `a${index}`, title: id }));
  const crossed = shiftNode(mains, 'R1', 1, -1, 10)!;
  const crossedLayout = layoutMap('Root', withChanges(mains, [crossed.node]));
  assert.equal(crossedLayout.nodes.find(item => item.id === 'R1')?.side, -1);
  const back = shiftNode(mains, 'L2', -1, 1, 10)!;
  assert.equal(layoutMap('Root', withChanges(mains, [back.node])).nodes.find(item => item.id === 'L2')?.side, 1);

  const folded = { ...mains[0], collapsed: true };
  const kid = node({ id: 'K', parent: 'R1', rank: 'a0', title: 'Kid' });
  const tree = [folded, mains[1], mains[2], mains[3], kid];
  const demoted = shiftNode(tree, 'R2', 1, 1, 20)!;
  assert.equal(demoted.node.parent, 'R1');
  assert.equal(demoted.unfolded?.collapsed, false);
  assert.deepEqual(order(withChanges(tree, [demoted.node]), 'R1'), ['K', 'R2']);
  assert.equal(shiftNode(tree, 'R1', 1, 1, 20), undefined, 'nothing above to demote under');

  const promoted = shiftNode(tree, 'K', 1, -1, 30)!;
  assert.equal(promoted.node.parent, '');
  assert.deepEqual(order(withChanges(tree, [promoted.node]), ''), ['R1', 'K', 'R2', 'L1', 'L2']);
});

test('Option-Backspace deletes only the node and reattaches its children in its place', () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'Alpha' });
  const b = node({ id: 'B', parent: 'A', rank: 'a0', title: 'Before' });
  const m = node({ id: 'M', parent: 'A', rank: 'a1', title: 'Middle' });
  const m1 = node({ id: 'M1', parent: 'M', rank: 'a0', title: 'Kid 1' });
  const m2 = node({ id: 'M2', parent: 'M', rank: 'a1', title: 'Kid 2' });
  const m2a = node({ id: 'M2A', parent: 'M2', rank: 'a0', title: 'Grandkid' });
  const z = node({ id: 'Z', parent: 'A', rank: 'a2', title: 'After' });
  const all = [a, b, m, m1, m2, m2a, z];
  const changed = deleteSingleNode(all, 'M', 40);
  assert.equal(changed[0].id, 'M');
  assert.equal(changed[0].trashed, 40);
  assert.deepEqual(changed.slice(1).map(item => item.id), ['M1', 'M2']);
  const after = withChanges(all, changed);
  assert.deepEqual(order(after, 'A'), ['B', 'M1', 'M2', 'Z']);
  assert.deepEqual(order(after, 'M2'), ['M2A'], 'grandchildren stay with their parent');
  assert.deepEqual(deleteSingleNode(all, rootID, 40), []);
});

test('deleting a selection trashes every selected subtree once, and undo restores it in one step', async () => {
  const a = { ...node({ id: 'A', parent: '', rank: 'a0', title: 'Alpha' }), board: 'BOARD' };
  const a1 = { ...node({ id: 'A1', parent: 'A', rank: 'a0', title: 'One' }), board: 'BOARD' };
  const b = { ...node({ id: 'B', parent: '', rank: 'a1', title: 'Beta' }), board: 'BOARD' };
  const c = { ...node({ id: 'C', parent: '', rank: 'a2', title: 'Gamma' }), board: 'BOARD' };
  const all = [a, a1, b, c];
  const trashed = deleteNodes(all, ['A', 'A1', 'B'], 50);
  assert.deepEqual(trashed.map(item => item.id).sort(), ['A', 'A1', 'B']);

  const store = new MindMapStore();
  store.connect(memoryWriter().writer);
  store.receive(new Map(all.map(item => [item.id, item])));
  const history = new MindMapHistory();
  history.push({ before: trashed.map(item => store.node(item.id)!), after: trashed, selectBefore: 'B', selectAfter: rootID });
  store.changeAll(trashed);
  assert.ok(['A', 'A1', 'B'].every(id => (store.node(id)?.trashed ?? 0) > 0));
  store.applySnapshots(history.popUndo()!.before);
  assert.ok(['A', 'A1', 'B', 'C'].every(id => store.node(id)?.trashed === 0));
  store.applySnapshots(history.popRedo()!.after);
  assert.ok(['A', 'A1', 'B'].every(id => (store.node(id)?.trashed ?? 0) > 0));
  await settle();
});

test('folding a selection folds every open branch, then unfolds them all, and focus lays out one subtree', () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'Alpha', collapsed: true });
  const a1 = node({ id: 'A1', parent: 'A', rank: 'a0', title: 'One' });
  const b = node({ id: 'B', parent: '', rank: 'a1', title: 'Beta' });
  const b1 = node({ id: 'B1', parent: 'B', rank: 'a0', title: 'Two' });
  const b1x = node({ id: 'B1X', parent: 'B1', rank: 'a0', title: 'Deep' });
  const leaf = node({ id: 'L', parent: '', rank: 'a2', title: 'Leaf' });
  const all = [a, a1, b, b1, b1x, leaf];
  const folded = foldNodes(all, ['A', 'B', 'L'], 60);
  assert.deepEqual(folded.map(item => [item.id, item.collapsed]), [['B', true]]);
  const unfolded = foldNodes(withChanges(all, folded), ['A', 'B'], 61);
  assert.deepEqual(unfolded.map(item => [item.id, item.collapsed]).sort(), [['A', false], ['B', false]]);

  const focus = focusNodes(all, 'B', '#1C7ED6');
  assert.deepEqual(focus.map(item => [item.id, item.parent]), [['B1', ''], ['B1X', 'B1']]);
  const layout = layoutMap('Beta', focus);
  assert.deepEqual(layout.nodes.map(item => item.id), [rootID, 'B1', 'B1X']);
  assert.equal(layout.nodes[1].color, '#1C7ED6');
});
