import assert from 'node:assert/strict';
import test from 'node:test';
import { clearClips, clipboardLimit, loadClips, rememberClip, removeClip } from '../src/clipboard.ts';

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
