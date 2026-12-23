import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { emptySnapshot, fetchNotes, refusedOptionalTypes, type Database } from '../src/cloud.ts';
import { connectionFields, connectionFromFields, connectionRecordType, noteRecordTypes } from '../src/cloudSchema.ts';
import {
  canConnect, changedLinkFields, curveLink, defaultLinkWidth, deleteSubtree, expiredLinks, layoutMap, linkHit, linkHitSteps, linkHitTolerance,
  linkMarkers, linkPaths, maxLinkWidth, mergeLink, minLinkWidth, MindMapHistory, newConnection, restyleLink, retitleLink, rootID,
  textLinkColor, trashLink, trashLinksTouching, trashRetentionMs, type LinkPath, type MapConnection, type MapNode,
} from '../src/mindmap/model.ts';
import { exportRect } from '../src/mindmap/export.ts';
import { MindMapLinkStore, MindMapStore, type ConnectionWriter, type RecordSave } from '../src/mindmap/store.ts';

type Input = { id: string; parent: string; rank: string; title: string; dx?: number; dy?: number; floating?: boolean; trashed?: number };
type LinkInput = { id: string; from: string; to: string; title?: string; curveX?: number; curveY?: number; trashed?: number };
type Fixtures = {
  connections: {
    spec: { markers: string[]; minWidth: number; maxWidth: number; defaultWidth: number; textColor: string; hitTolerance: number; hitSteps: number };
    paths: { name: string; title: string; nodes: Input[]; links: LinkInput[]; expected: LinkPath[]; hits: { x: number; y: number; expected: string | null }[] }[];
    curves: { x: number | null; y: number; expected: [number, number] }[];
  };
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/mindmap-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const node = (input: Input): MapNode => ({ board: 'BOARD', rev: 1, modified: 0, collapsed: false, color: '', trashed: 0, ...input });
const link = (input: LinkInput): MapConnection => ({
  ...newConnection('BOARD', input.from, input.to, 0, input.id), title: input.title ?? '', curveX: input.curveX ?? 0, curveY: input.curveY ?? 0, trashed: input.trashed ?? 0,
});
const settle = () => new Promise(resolve => setTimeout(resolve, 5));

test('connection constants and geometry match the shared fixtures', () => {
  const spec = fixtures.connections.spec;
  assert.deepEqual({ markers: [...linkMarkers], minWidth: minLinkWidth, maxWidth: maxLinkWidth, defaultWidth: defaultLinkWidth, textColor: textLinkColor, hitTolerance: linkHitTolerance, hitSteps: linkHitSteps }, spec);
  for (const item of fixtures.connections.paths) {
    const drawn = linkPaths(layoutMap(item.title, item.nodes.map(node)), item.links.map(link));
    assert.deepEqual(drawn, item.expected, item.name);
    for (const hit of item.hits) assert.equal(linkHit(drawn, hit.x, hit.y) ?? null, hit.expected, `${item.name} at ${hit.x},${hit.y}`);
  }
  const base = link({ id: 'X', from: 'A', to: 'B' });
  for (const item of fixtures.connections.curves) {
    const next = curveLink(base, item.x ?? Number.NaN, item.y, 1);
    assert.deepEqual(next ? [next.curveX, next.curveY] : [0, 0], item.expected, `${item.x},${item.y}`);
  }
});

test('a connection joins two different nodes that are not parent and child, once per pair', () => {
  const nodes = [
    node({ id: 'A', parent: '', rank: 'a0', title: 'A' }),
    node({ id: 'A1', parent: 'A', rank: 'a0', title: 'A1' }),
    node({ id: 'B', parent: '', rank: 'a1', title: 'B' }),
    node({ id: 'M', parent: '', rank: 'a2', title: 'M', floating: true, dy: 200 }),
    node({ id: 'T', parent: '', rank: 'a3', title: 'T', trashed: 4 }),
  ];
  assert.equal(canConnect('A1', 'B', nodes, []), true);
  assert.equal(canConnect('A', 'A', nodes, []), false, 'not to itself');
  assert.equal(canConnect('A', 'A1', nodes, []), false, 'not to its child');
  assert.equal(canConnect('A1', 'A', nodes, []), false, 'not to its parent');
  assert.equal(canConnect(rootID, 'B', nodes, []), false, 'a main branch already hangs from the map name');
  assert.equal(canConnect(rootID, 'A1', nodes, []), true);
  assert.equal(canConnect('M', rootID, nodes, []), true, 'a main node of its own is not under the map name');
  assert.equal(canConnect('A1', 'T', nodes, []), false, 'not to a trashed node');
  assert.equal(canConnect('A1', 'GONE', nodes, []), false, 'not to a missing node');
  const existing = [link({ id: 'L', from: 'A1', to: 'B' })];
  assert.equal(canConnect('B', 'A1', nodes, existing), false, 'one line per pair, either way');
  assert.equal(canConnect('B', 'A1', nodes, [trashLink(existing[0], 5)]), true, 'a deleted line frees the pair');
});

test('editing a connection bumps its revision and a no-op edit changes nothing', () => {
  const base = link({ id: 'L', from: 'A', to: 'B' });
  assert.equal(base.endMarker, 'arrow');
  assert.equal(base.startMarker, 'none');
  assert.equal(base.dashed, true);
  assert.equal(base.width, defaultLinkWidth);
  const titled = retitleLink(base, '  depends on ', 5)!;
  assert.equal(titled.title, 'depends on');
  assert.equal(titled.rev, 2);
  assert.equal(retitleLink(titled, 'depends on', 6), undefined);
  const styled = restyleLink(base, { startMarker: 'dot', endMarker: 'bogus', width: 40, dashed: false, color: '#abcdef' }, 7)!;
  assert.deepEqual([styled.startMarker, styled.endMarker, styled.width, styled.dashed, styled.color], ['dot', 'arrow', maxLinkWidth, false, '#ABCDEF']);
  assert.equal(restyleLink(styled, { dashed: false }, 8), undefined);
  assert.equal(restyleLink(base, { color: textLinkColor }, 8)?.color, textLinkColor);
  assert.equal(restyleLink(base, { color: 'red' }, 8), undefined, 'an unknown color is the accent, which it already is');
  assert.equal(curveLink(base, 0, 0, 9), undefined);
  assert.deepEqual(changedLinkFields(base, styled), ['style']);
  assert.deepEqual(changedLinkFields(undefined, base), ['ends', 'title', 'curve', 'style', 'trashed']);
});

test('merging keeps the groups this tab has not sent, and expiry finds lines trashed long ago', () => {
  const local = { ...link({ id: 'L', from: 'A', to: 'B' }), title: 'mine', rev: 3, modified: 30 };
  const server = { ...link({ id: 'L', from: 'A', to: 'B' }), curveX: 20, rev: 4, modified: 20 };
  const merged = mergeLink(server, local, new Set(['title'] as const));
  assert.equal(merged.title, 'mine');
  assert.equal(merged.curveX, 20);
  assert.equal(merged.rev, 4);
  assert.equal(merged.modified, 30);
  const old = { ...local, trashed: 1 };
  assert.deepEqual(expiredLinks([local, old], trashRetentionMs + 10).map(item => item.id), ['L']);
});

test('connection records round-trip through CloudKit fields, and a record without style takes the defaults', () => {
  assert.ok(noteRecordTypes.includes(connectionRecordType));
  assert.equal(connectionRecordType, 'MindMapConnection');
  const full = { ...link({ id: 'L', from: 'A', to: rootID, title: 'why', curveX: 12.5, curveY: -8 }), startMarker: 'dot', width: 4, dashed: false, color: textLinkColor, rev: 3, modified: 99 };
  const fields = connectionFields(full);
  assert.deepEqual(fields.board, { value: { recordName: 'BOARD', zoneID: { zoneName: 'Notes' }, action: 'NONE' }, type: 'REFERENCE' });
  assert.deepEqual(fields.fromNode, { value: 'A' });
  assert.deepEqual(fields.toNode, { value: rootID });
  assert.deepEqual(fields.curveX, { value: 12.5, type: 'DOUBLE' });
  assert.deepEqual(fields.lineWidth, { value: 4, type: 'INT64' });
  assert.deepEqual(fields.dashed, { value: 0, type: 'INT64' });
  assert.deepEqual(fields.modified, { value: 99, type: 'TIMESTAMP' });
  assert.deepEqual(connectionFromFields('L', fields, 'tag'), { ...full, tag: 'tag' });
  const partial = connectionFields(full, ['title']);
  assert.deepEqual(Object.keys(partial).sort(), ['board', 'modified', 'rev', 'title']);
  const bare = connectionFromFields('L', { board: fields.board, fromNode: fields.fromNode, toNode: fields.toNode });
  assert.deepEqual([bare?.startMarker, bare?.endMarker, bare?.width, bare?.dashed, bare?.color, bare?.curveX], ['none', 'arrow', defaultLinkWidth, true, '', 0]);
  assert.equal(connectionFromFields('L', { board: fields.board, fromNode: fields.fromNode }), undefined, 'a line needs both ends');
  assert.equal(connectionFromFields('L', { fromNode: fields.fromNode, toNode: fields.toNode }), undefined, 'and a map');
});

function memoryWriter(failWith = '') {
  const saved = new Map<string, MapConnection>();
  const writer: ConnectionWriter = {
    async save(writes) {
      const results = new Map<string, RecordSave<MapConnection>>();
      for (const write of writes) {
        if (failWith) { results.set(write.node.id, { failed: failWith }); continue; }
        saved.set(write.node.id, write.node);
        results.set(write.node.id, { node: { ...write.node, tag: 't' } });
      }
      return results;
    },
    async remove(ids) { return [...ids]; },
  };
  return { writer, saved };
}

test('the connection store shows a new line at once, saves it, and says when the record type is missing', async () => {
  const links = new MindMapLinkStore();
  const memory = memoryWriter();
  links.connect(memory.writer);
  links.change(link({ id: 'L', from: 'A', to: 'B' }));
  assert.equal(links.nodes('board').length, 1);
  await settle();
  assert.equal(memory.saved.get('L')?.to, 'B');

  const blocked = new MindMapLinkStore();
  blocked.connect(memoryWriter('BAD_REQUEST').writer);
  blocked.change(link({ id: 'L', from: 'A', to: 'B' }));
  await settle();
  assert.match(blocked.status(), /MindMapConnection record type/);
  assert.equal(blocked.node('L')?.from, 'A', 'the line stays on this tab');
  blocked.reset();
});

test('deleting a node trashes its connections in the same undo step, and undo brings them back', async () => {
  const a = node({ id: 'A', parent: '', rank: 'a0', title: 'A' });
  const a1 = node({ id: 'A1', parent: 'A', rank: 'a0', title: 'A1' });
  const b = node({ id: 'B', parent: '', rank: 'a1', title: 'B' });
  const toChild = link({ id: 'L1', from: 'B', to: 'A1' });
  const unrelated = link({ id: 'L2', from: rootID, to: 'A1', trashed: 3 });
  const kept = link({ id: 'L3', from: 'B', to: rootID });
  const store = new MindMapStore();
  const links = new MindMapLinkStore();
  store.receive(new Map([a, a1, b].map(item => [item.id, item])));
  links.receive(new Map([toChild, unrelated, kept].map(item => [item.id, item])));
  const history = new MindMapHistory();

  const trashed = deleteSubtree([a, a1, b], 'A', 50);
  const removed = new Set(trashed.map(item => item.id));
  const linksAfter = trashLinksTouching(removed, links.getSnapshot().values(), 50);
  assert.deepEqual(linksAfter.map(item => item.id), ['L1'], 'only live lines that end in the subtree');
  const linksBefore = linksAfter.map(item => links.node(item.id)!);
  history.push({ before: trashed.map(item => store.node(item.id)!), after: trashed, selectBefore: 'A', selectAfter: rootID, linksBefore, linksAfter });
  store.changeAll(trashed);
  links.changeAll(linksAfter);
  assert.ok((links.node('L1')?.trashed ?? 0) > 0);
  assert.equal(links.node('L3')?.trashed, 0);

  const undo = history.popUndo()!;
  store.applySnapshots(undo.before);
  links.applySnapshots(undo.linksBefore ?? []);
  assert.equal(store.node('A1')?.trashed, 0);
  assert.equal(links.node('L1')?.trashed, 0);
  assert.ok((links.node('L1')?.rev ?? 0) > linksAfter[0].rev, 'the restore is a newer revision');

  const redo = history.popRedo()!;
  links.applySnapshots(redo.linksAfter ?? []);
  assert.ok((links.node('L1')?.trashed ?? 0) > 0);

  const created = newConnection('BOARD', 'B', 'A1', 60, 'NEW');
  history.push({ before: [], after: [], selectBefore: rootID, selectAfter: rootID, linksBefore: [trashLink(created, created.modified)], linksAfter: [created] });
  links.change(created);
  links.applySnapshots(history.popUndo()!.linksBefore ?? []);
  assert.ok((links.node('NEW')?.trashed ?? 0) > 0, 'undoing a new line removes it');
  await settle();
});

test('a map saved before connections loads unchanged, and export bounds hold every line', () => {
  const nodes = [node({ id: 'A', parent: '', rank: 'a0', title: 'A' }), node({ id: 'B', parent: '', rank: 'a1', title: 'B' })];
  const layout = layoutMap('Map', nodes);
  assert.deepEqual(linkPaths(layout, []), []);
  assert.deepEqual(exportRect(layout, []), exportRect(layout));
  const bent = linkPaths(layout, [link({ id: 'L', from: 'A', to: 'B', curveY: -400 })]);
  const rect = exportRect(layout, bent);
  assert.ok(rect.y <= bent[0].midY - 40, 'the bend is inside the file');
});

test('a zone read refused for the connection type leaves out only that type', async () => {
  assert.deepEqual(refusedOptionalTypes({ serverErrorCode: 'BAD_REQUEST', reason: 'Did not find record type: MindMapConnection' }), ['MindMapConnection']);
  const asked: string[][] = [];
  const db: Database = { async fetchRecordZoneChanges([options]) {
    asked.push(options.desiredRecordTypes);
    if (options.desiredRecordTypes.includes('MindMapConnection')) throw { serverErrorCode: 'BAD_REQUEST', reason: 'Did not find record type: MindMapConnection' };
    return { zones: [{ records: [
      { recordName: 'N', recordType: 'Note', fields: { path: { value: 'A.md' }, body: { value: '# A' }, modified: { value: 1 }, pinned: { value: 0 } } },
    ], syncToken: 'done' }] };
  } };
  const snap = await fetchNotes(db, emptySnapshot(), new AbortController().signal);
  assert.equal(snap.notes.size, 1);
  assert.ok(!asked[asked.length - 1].includes('MindMapConnection'));
  assert.ok(asked[asked.length - 1].includes('MindMapNode'), 'mind map nodes still load');
});

test('a connection record in the zone is read into the snapshot', async () => {
  const fields = connectionFields(link({ id: 'L', from: 'A', to: 'B', title: 'x' }));
  const db: Database = { async fetchRecordZoneChanges() {
    return { zones: [{ records: [{ recordName: 'L', recordType: 'MindMapConnection', recordChangeTag: 'c1', fields }], syncToken: 'done' }] };
  } };
  const snap = await fetchNotes(db, emptySnapshot(), new AbortController().signal);
  assert.equal(snap.connections?.get('L')?.title, 'x');
  assert.equal(snap.connections?.get('L')?.tag, 'c1');
});
