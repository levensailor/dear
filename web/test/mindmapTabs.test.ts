import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { defaultMapName, isMindMapFolder, mapBody, mapNoteIn, parseMap, renameMap } from '../src/mindmap/model.ts';
import {
  closedMap, closedMapsIn, mapTabsIn, newMapName, newTabRank, orderedTabs, reopenedMap, reorderedTabs, rerankedMap, type TabEntry,
} from '../src/mindmap/tabs.ts';

type Fixtures = {
  defaultName: string;
  bodies: { name: string; input: string; canonical: string; rank: string; home: string }[];
  names: { taken: string[]; expected: string }[];
  orders: { name: string; primary: string; entries: TabEntry[]; expected: string[] }[];
  newRanks: { entries: TabEntry[]; expected: string }[];
  reorders: { name: string; primary: string; entries: TabEntry[]; id: string; index: number; expected: TabEntry[] }[];
  homes: { input: string; home: string; closed: string }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/mindmap-tabs-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

test('the default map name matches the Mac and iPhone', () => {
  assert.equal(fixtures.defaultName, defaultMapName);
});

test('map bodies keep their tab rank and home folder in one canonical form', () => {
  for (const c of fixtures.bodies) {
    const doc = parseMap(c.input);
    assert.ok(doc, c.name);
    assert.equal(doc.rank, c.rank, c.name);
    assert.equal(doc.home, c.home, c.name);
    assert.equal(mapBody(doc), c.canonical, c.name);
  }
});

test('new maps are named Mind Map, then the next free number', () => {
  for (const c of fixtures.names) assert.equal(newMapName(c.taken), c.expected, c.taken.join(', '));
});

test('tabs order maps from before tabs first, then by rank and id', () => {
  for (const c of fixtures.orders) assert.deepEqual(orderedTabs(c.entries, c.primary).map(entry => entry.id), c.expected, c.name);
});

test('a new tab ranks after every ranked map', () => {
  for (const c of fixtures.newRanks) assert.equal(newTabRank(c.entries), c.expected);
});

test('a reorder saves only the ranks that change and lands the tab where it was dropped', () => {
  for (const c of fixtures.reorders) {
    const saved = reorderedTabs(c.entries, c.primary, c.id, c.index);
    assert.deepEqual(saved, c.expected, c.name);
    const ranks = new Map(c.entries.map(entry => [entry.id, entry.rank]));
    for (const entry of saved) ranks.set(entry.id, entry.rank);
    const order = orderedTabs([...ranks].map(([id, rank]) => ({ id, rank })), c.primary).map(entry => entry.id);
    assert.equal(order.indexOf(c.id), Math.min(c.index, c.entries.length - 1), c.name);
  }
});

test('closing a map remembers its folder and reopening forgets it', () => {
  for (const c of fixtures.homes) {
    const closed = closedMap(c.input, c.home);
    assert.equal(closed, c.closed);
    const reopened = reopenedMap(closed!);
    assert.ok(reopened);
    assert.equal(parseMap(reopened)?.home, '');
    assert.equal(parseMap(reopened)?.rank, parseMap(c.input)?.rank);
  }
  assert.equal(reopenedMap('# M\n\n<!-- dear-mindmap {"v":1} -->\n'), undefined);
  assert.equal(closedMap('# Just a note', 'Plans'), undefined);
});

test('renaming a map keeps its tab place, and a matching rank saves nothing', () => {
  const body = '# Plans\n\n<!-- dear-mindmap {"v":1,"rank":"a2","home":"Maps"} -->\n';
  const renamed = parseMap(renameMap(body, 'Trips')!);
  assert.deepEqual(renamed, { name: 'Trips', version: 1, rank: 'a2', home: 'Maps' });
  assert.equal(rerankedMap(body, 'a2'), undefined);
  assert.equal(rerankedMap(body, 'a3'), '# Plans\n\n<!-- dear-mindmap {"v":1,"rank":"a3","home":"Maps"} -->\n');
});

const map = (name: string, rank = '', home = '') => mapBody({ name, version: 1, rank, home });

test('a folder lists its open maps as tabs and its closed maps for reopening', () => {
  const notes = [
    { id: 'PRIMARY', folder: 'Plans', path: 'Plans/Mind Map.md', body: map('Plans'), modified: 1 },
    { id: 'B', folder: 'Plans', path: 'Plans/Trips.md', body: map('Trips', 'a1'), modified: 2 },
    { id: 'A', folder: 'Plans', path: 'Plans/Work.md', body: map('Work', 'a0'), modified: 3 },
    { id: 'L', folder: 'Plans', path: 'Plans/Later.md', body: '', partial: true, kind: 'mindmap', title: 'Later', modified: 4 },
    { id: 'C', folder: '_Trash', path: '_Trash/Old.md', body: map('Old', 'a2', 'Plans'), modified: 5 },
    { id: 'D', folder: '_Trash', path: '_Trash/Older.md', body: map('Older', '', 'Plans'), modified: 4 },
    { id: 'E', folder: '_Trash', path: '_Trash/Other.md', body: map('Other', '', 'Elsewhere'), modified: 9 },
    { id: 'N', folder: 'Plans', path: 'Plans/Note.md', body: '# A note', modified: 6 },
  ];
  assert.deepEqual(mapTabsIn(notes, 'Plans', 'primary').map(tab => [tab.id, tab.name]), [['PRIMARY', 'Plans'], ['L', 'Later'], ['A', 'Work'], ['B', 'Trips']]);
  assert.deepEqual(closedMapsIn(notes, 'Plans').map(tab => tab.name), ['Old', 'Older']);
  assert.equal(mapNoteIn(notes, 'Plans', 'primary')?.id, 'PRIMARY');
  assert.deepEqual(mapTabsIn(notes, '_Trash'), []);
});

test('an existing map from before tabs is the one tab, unchanged, and a new tab lands after it', () => {
  const legacy = '# Plans\n\n<!-- dear-mindmap {"v":1} -->\n';
  const notes = [{ id: 'PRIMARY', folder: 'Plans', path: 'Plans/Mind Map.md', body: legacy }];
  const tabs = mapTabsIn(notes, 'Plans', 'PRIMARY');
  assert.deepEqual(tabs.map(tab => [tab.id, tab.rank, tab.name]), [['PRIMARY', '', 'Plans']]);
  assert.equal(mapBody(parseMap(legacy)!), legacy);
  const added = { id: 'NEW', rank: newTabRank(tabs) };
  assert.deepEqual(orderedTabs([added, ...tabs], 'PRIMARY').map(entry => entry.id), ['PRIMARY', 'NEW']);
});

test('a folder whose last tab was closed stays a mind map folder', () => {
  const notes = [{ id: 'C', folder: '_Trash', path: '_Trash/Old.md', body: map('Old', 'a0', 'Plans') }];
  assert.equal(isMindMapFolder('Plans', notes), true);
  assert.equal(isMindMapFolder('Notes', notes), false);
  assert.equal(isMindMapFolder('_Trash', notes), false);
});
