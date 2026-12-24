import assert from 'node:assert/strict';
import test from 'node:test';
import { noteFromFields } from '../src/library.ts';
import { decodeLibrary, encodeLibrary, libraryOwner, memoryLibraryCache } from '../src/noteCache.ts';

const note = noteFromFields('OLD', 'Personal/Field Notes.md', '# Field Notes\n\nRiver birds', 1_000, true, 't1');

test('a finished library round-trips through the cache, including shells', () => {
  const shell = { ...noteFromFields('NEW', 'Inbox/New.md', '', 2, false), partial: true as const, body: '', title: 'New', tags: [], links: [] };
  const raw = encodeLibrary({ notes: new Map([[note.id, note], [shell.id, shell]]), token: 'cursor', complete: true });
  assert.ok(raw);
  const restored = decodeLibrary(raw)!;
  assert.equal(restored.token, 'cursor');
  assert.equal(restored.complete, true);
  const kept = restored.notes.get('OLD')!;
  assert.equal(kept.body, note.body);
  assert.equal(kept.title, 'Field Notes');
  assert.equal(kept.pinned, true);
  assert.equal(kept.changeTag, 't1');
  assert.equal(kept.folder, 'Personal');
  const partial = restored.notes.get('NEW')!;
  assert.equal(partial.partial, true);
  assert.equal(partial.title, 'New');
  assert.equal(partial.body, '');
});

test('Kanban card records come back from the cache, because the cached token only brings later changes', () => {
  const card = { id: 'CARD', board: 'BOARD', lane: 'LANE', rank: 'a0', title: 'task', text: 'details', rev: 2, trashed: 0, modified: 9, tag: 'tag' };
  const raw = encodeLibrary({ notes: new Map([[note.id, note]]), cards: new Map([[card.id, card]]), token: 'cursor', complete: true })!;
  assert.deepEqual(decodeLibrary(raw)?.cards?.get('CARD'), card);
  assert.equal(decodeLibrary('{"v":5,"token":"cursor","notes":[],"cards":[{"id":"X"}]}')?.cards?.size, 0);
  assert.equal(decodeLibrary('{"v":1,"token":"cursor","notes":[]}'), undefined, 'a cache from before cards were kept is read again from the start');
});

test('mind map node records come back from the cache, and a cache from before nodes is read again', () => {
  const node = { id: 'NODE', board: 'BOARD', parent: '', rank: 'a0', title: 'Goals', collapsed: true, color: '#1C7ED6', rev: 2, trashed: 0, modified: 9, tag: 'tag' };
  const raw = encodeLibrary({ notes: new Map([[note.id, note]]), nodes: new Map([[node.id, node]]), token: 'cursor', complete: true })!;
  assert.deepEqual(decodeLibrary(raw)?.nodes?.get('NODE'), node);
  assert.equal(decodeLibrary('{"v":5,"token":"cursor","notes":[],"nodes":[{"id":"X"}]}')?.nodes?.size, 0);
  assert.equal(decodeLibrary('{"v":2,"token":"cursor","notes":[],"cards":[]}'), undefined);
  assert.equal(decodeLibrary('{"v":3,"token":"cursor","notes":[],"nodes":[]}'), undefined, 'a cache from before node positions is read again');
});

test('mind map connections come back from the cache, and a cache from before connections is read again', () => {
  const link = {
    id: 'LINK', board: 'BOARD', from: 'A', to: 'root', title: 'depends on', curveX: 24, curveY: -8, startMarker: 'dot', endMarker: 'arrow',
    width: 3, dashed: false, color: 'text', rev: 2, trashed: 0, modified: 9, tag: 'tag',
  };
  const raw = encodeLibrary({ notes: new Map([[note.id, note]]), connections: new Map([[link.id, link]]), token: 'cursor', complete: true })!;
  assert.deepEqual(decodeLibrary(raw)?.connections?.get('LINK'), link);
  assert.equal(decodeLibrary('{"v":5,"token":"cursor","notes":[],"connections":[{"id":"X"}]}')?.connections?.size, 0);
  assert.equal(decodeLibrary('{"v":4,"token":"cursor","notes":[],"nodes":[]}'), undefined, 'a cache from before connections is read again');
});

test('a moved node and a main node keep their position through the cache', () => {
  const moved = { id: 'MOVED', board: 'BOARD', parent: 'P', rank: 'a0', title: 'Moved', collapsed: false, color: '', rev: 3, trashed: 0, modified: 9, dx: 40, dy: -12 };
  const main = { id: 'MAIN', board: 'BOARD', parent: '', rank: 'a1', title: 'Main', collapsed: false, color: '', rev: 1, trashed: 0, modified: 9, dx: 0, dy: 220, floating: true };
  const raw = encodeLibrary({ notes: new Map([[note.id, note]]), nodes: new Map([[moved.id, moved], [main.id, main]]), token: 'cursor', complete: true })!;
  const restored = decodeLibrary(raw)!;
  assert.deepEqual(restored.nodes?.get('MOVED'), moved);
  const { dx: _dx, ...mainWithoutZero } = main;
  assert.deepEqual(restored.nodes?.get('MAIN'), mainWithoutZero);
});

test('an unfinished library and a broken payload are not restored', () => {
  assert.equal(encodeLibrary({ notes: new Map([[note.id, note]]), token: 'cursor' }), undefined);
  assert.equal(encodeLibrary({ notes: new Map(), complete: true }), undefined);
  assert.equal(decodeLibrary('{"v":5,"token":"cursor","notes":[{}]}')?.notes.size, 0);
  assert.equal(decodeLibrary('not-json'), undefined);
  assert.equal(decodeLibrary('{"v":6,"token":"cursor","notes":[]}'), undefined);
});

test('each Apple Account keeps its own cached library', async () => {
  const cache = memoryLibraryCache();
  const first = { notes: new Map([[note.id, note]]), token: 'a', complete: true };
  await cache.write('iCloud.com.example', 'apple-a', first);
  await cache.write('iCloud.com.example', 'apple-b', { notes: new Map(), token: 'b', complete: true });
  assert.equal((await cache.read('iCloud.com.example', 'apple-a'))?.token, 'a');
  assert.equal((await cache.read('iCloud.com.example', 'apple-a'))?.notes.get('OLD')?.title, 'Field Notes');
  await cache.retain('iCloud.com.example', 'apple-a');
  assert.equal((await cache.read('iCloud.com.example', 'apple-a'))?.token, 'a');
  assert.equal(await cache.read('iCloud.com.example', 'apple-b'), undefined);
  await cache.forget('iCloud.com.example', 'apple-a');
  assert.equal(await cache.read('iCloud.com.example', 'apple-a'), undefined);
  assert.equal(libraryOwner({ userRecordName: 'apple-a' }), 'apple-a');
  assert.equal(libraryOwner({ user: { recordName: 'apple-b' } }), 'apple-b');
  assert.equal(libraryOwner(null), undefined);
});
