import assert from 'node:assert/strict';
import test from 'node:test';
import { clearClips, clipboardLimit, loadBook, loadClips, mergeClipboard, rememberClip, removeClip, fitClipboard, type ClipboardBook } from '../src/clipboard.ts';

function memory() {
  const values = new Map<string, string>();
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => { values.set(key, value); },
  };
}

test('clipboard history keeps the newest 40 and moves a repeat to the front', () => {
  const store = memory();
  for (let i = 0; i < clipboardLimit + 5; i += 1) rememberClip(`item ${i}`, i, store);
  const full = loadClips(store);
  assert.equal(full.length, clipboardLimit);
  assert.equal(full[0].text, `item ${clipboardLimit + 4}`);
  assert.equal(full.at(-1)?.text, 'item 5');
  const again = rememberClip('item 10', 100, store);
  assert.equal(again[0].text, 'item 10');
  assert.equal(again.filter(item => item.text === 'item 10').length, 1);
  assert.equal(again.length, clipboardLimit);
  assert.equal(removeClip(again[0].id, store)[0].text === 'item 10', false);
  assert.deepEqual(clearClips(store), []);
  assert.deepEqual(rememberClip('   ', 1, store), []);
});

const localID = '11111111-1111-4111-8111-111111111111';
const remoteID = '22222222-2222-4222-8222-222222222222';

test('clipboard history from another device merges, and a removal stays removed', () => {
  const store = memory();
  store.setItem('dear.clipboard', JSON.stringify([{ id: localID, text: 'kept', at: 5 }]));
  assert.equal(loadClips(store)[0].text, 'kept');
  const local: ClipboardBook = { items: [{ id: localID, text: 'local', at: 10 }], removed: [], cleared: 0 };
  const remote: ClipboardBook = { items: [{ id: remoteID, text: 'remote', at: 20 }], removed: [], cleared: 0 };
  const merged = mergeClipboard(local, remote, 100);
  assert.deepEqual(merged.book.items.map(item => item.text), ['remote', 'local']);
  assert.equal(merged.writeRemote, true);
  const removed = mergeClipboard({ items: [], removed: [{ id: localID, at: 50 }], cleared: 0 }, { items: [{ id: localID, text: 'secret', at: 40 }], removed: [], cleared: 0 }, 100);
  assert.equal(removed.book.items.length, 0);
  const cleared = mergeClipboard({ items: [], removed: [], cleared: 80 }, { items: [{ id: localID, text: 'old', at: 70 }], removed: [], cleared: 0 }, 100);
  assert.equal(cleared.book.items.length, 0);
  assert.deepEqual(loadBook(store).items.map(item => item.text), ['kept']);
});

test('a picture stays in the local history when it does not fit in the shared record', () => {
  const image = `data:image/png;base64,${'A'.repeat(400_000)}`;
  const book: ClipboardBook = {
    items: [
      { id: localID, text: 'new', at: 2, image },
      { id: remoteID, text: 'old', at: 1, image },
    ],
    removed: [],
    cleared: 0,
  };
  const fitted = fitClipboard(book);
  assert.equal(fitted.items[0].image, image);
  assert.equal(fitted.items[1].image, undefined);
  assert.equal(fitted.items[1].text, 'old');
  const merged = mergeClipboard(book, fitted, 10);
  assert.equal(merged.book.items[1].image, image);
  assert.equal(merged.writeLocal, false);
  assert.equal(fitClipboard(merged.book).items[1].image, undefined);
});
