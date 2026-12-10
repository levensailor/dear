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

test('an unfinished library and a broken payload are not restored', () => {
  assert.equal(encodeLibrary({ notes: new Map([[note.id, note]]), token: 'cursor' }), undefined);
  assert.equal(encodeLibrary({ notes: new Map(), complete: true }), undefined);
  assert.equal(decodeLibrary('{"v":1,"token":"cursor","notes":[{}]}')?.notes.size, 0);
  assert.equal(decodeLibrary('not-json'), undefined);
  assert.equal(decodeLibrary('{"v":2,"token":"cursor","notes":[]}'), undefined);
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
