import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import { BOARD_LIMIT, boardBody, boardByteLength, emptyBoard, fitsBoardBudget, inspirationRoots, isInspirationFolder, readBoard } from '../src/inspiration.ts';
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

test('Inspiration board enforces the 900 KB CloudKit budget and 128x128 photo size', () => {
  const globeSource = readFileSync(new URL('../../shared/inspiration/globe.js', import.meta.url), 'utf8');
  const sandbox: { window: Record<string, unknown>; TextEncoder: typeof TextEncoder } = { window: {}, TextEncoder };
  vm.runInNewContext(globeSource, sandbox);
  const globe = sandbox.window.DearInspiration as {
    PHOTO: number;
    BOARD_LIMIT: number;
    boardByteLength: (board: ReturnType<typeof emptyBoard>) => number;
    fitsBoardBudget: (board: ReturnType<typeof emptyBoard>, limit?: number) => boolean;
  };

  assert.equal(globe.PHOTO, 128);
  assert.equal(globe.BOARD_LIMIT, BOARD_LIMIT);

  // 20 images at ~12 KB raw JPEG (~16 KB base64 each) fit comfortably under 900 KB.
  const twenty = emptyBoard();
  const samplePhoto = 'data:image/jpeg;base64,' + 'A'.repeat(16_000);
  for (let i = 0; i < 20; i++) {
    const id = `b${i}`;
    twenty.entities.push({ id, kind: 'bubble', theta: i * 0.2, phi: 1.2, scale: 1, title: `Photo ${i}`, imageId: id });
    twenty.media[id] = samplePhoto;
  }
  assert.equal(fitsBoardBudget(twenty), true);
  assert.equal(globe.fitsBoardBudget(twenty), true);
  assert.equal(globe.boardByteLength(twenty), boardByteLength(twenty));

  // A board exceeding 900 KB is rejected by the budget check.
  const full = emptyBoard();
  const hugePhoto = 'data:image/jpeg;base64,' + 'B'.repeat(160_000);
  for (let i = 0; i < 6; i++) {
    const id = `h${i}`;
    full.entities.push({ id, kind: 'bubble', theta: i * 0.3, phi: 1.2, scale: 1, title: `Big ${i}`, imageId: id });
    full.media[id] = hugePhoto;
  }
  assert.ok(boardByteLength(full) > BOARD_LIMIT);
  assert.equal(fitsBoardBudget(full), false);
  assert.equal(globe.fitsBoardBudget(full), false);
});
