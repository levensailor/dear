import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { boardBody, emptyBoard, inspirationRoots, isInspirationFolder, readBoard } from '../src/inspiration.ts';
import { noteKind } from '../src/cloudSchema.ts';
import { folderName } from '../src/library.ts';

test('an Inspiration board round-trips through the note marker', () => {
  const board = {
    entities: [{ id: 'a', kind: 'text', theta: 0.2, phi: 1.1, scale: 1, title: 'a line' }],
    edges: [{ id: 'e', a: 'a', b: 'b' }],
    media: { pic: 'data:image/png;base64,aaa' },
    view: { yaw: 0.4, pitch: -0.2 },
  };
  const body = boardBody(board);
  assert.match(body, /^# Inspiration\n/);
  assert.deepEqual(readBoard(body), board);
  assert.deepEqual(readBoard('# Inspiration\n'), emptyBoard());
  assert.equal(noteKind('Inspiration/Inspiration.md', body), 'inspiration');
  assert.equal(folderName('Inspiration'), undefined);
  assert.deepEqual(inspirationRoots(['Inspiration', 'Notes', 'Inspiration 2']), ['Inspiration', 'Inspiration 2']);
  assert.equal(isInspirationFolder('Inspiration', ['Inspiration']), true);
  assert.equal(isInspirationFolder('Notes', ['Inspiration']), false);
});

test('the web globe files match the shared Inspiration board', () => {
  for (const name of ['globe.js', 'inspiration.css', 'three.min.js']) {
    const shared = readFileSync(new URL(`../../shared/inspiration/${name}`, import.meta.url));
    const web = readFileSync(new URL(`../public/inspiration/${name}`, import.meta.url));
    assert.equal(Buffer.compare(shared, web), 0, name);
  }
});
