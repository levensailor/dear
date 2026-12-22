import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import { BOARD_LIMIT, boardBody, boardByteLength, emptyBoard, fitsBoardBudget, inspirationBoards, inspirationNoteID, inspirationRoots, isInspirationFolder, mergeBoards, primaryInspirationNote, readBoard } from '../src/inspiration.ts';
import { boardNoteID } from '../src/kanban/model.ts';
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

test('a board saved by the Mac or iPhone reads on the web, and the host page saves a version', () => {
  const mac = '# Inspiration\n\n<!-- dear-inspiration {"entities":[{"id":"a","kind":"bubble","theta":1,"phi":1,"scale":1,"title":"Sea"}],"edges":[],"media":{},"view":{"yaw":0.5,"pitch":0.1}} -->\n';
  assert.equal(readBoard(mac).entities[0]?.title, 'Sea');
  assert.deepEqual(readBoard(mac).view, { yaw: 0.5, pitch: 0.1 });
  assert.deepEqual(readBoard(boardBody(emptyBoard()).replace('"version":1', '"version":2')), emptyBoard());
  const host = readFileSync(new URL('../../shared/inspiration/inspiration.html', import.meta.url), 'utf8');
  assert.match(host, /Object\.assign\(\{ version: 1 \}, board\)/);
});

test('every client shows the same Inspiration note, and extra boards merge into it', async () => {
  const body = (title: string, image?: string) => boardBody({
    entities: [{ id: title, kind: 'bubble', theta: 1, phi: 1, scale: 1, title, ...(image ? { imageId: image } : {}) }],
    edges: [],
    media: image ? { [image]: `data:image/jpeg;base64,${title}` } : {},
  });
  const stable = await inspirationNoteID('Inspiration');
  assert.equal(stable, await inspirationNoteID('inspiration/sub'));
  assert.notEqual(stable, await boardNoteID('Inspiration'));
  const notes = [
    { id: 'F0000000-0000-0000-0000-000000000000', folder: 'Inspiration', body: body('Late') },
    { id: 'B0000000-0000-0000-0000-000000000000', folder: 'Inspiration', body: body('Early', 'p') },
    { id: 'A0000000-0000-0000-0000-000000000000', folder: '_Trash', body: body('Gone') },
    { id: '10000000-0000-0000-0000-000000000000', folder: 'Inspiration', body: '# Stray note' },
    { id: '20000000-0000-0000-0000-000000000000', folder: 'Inspiration', body: '', partial: true, kind: 'inspiration' },
  ];
  assert.deepEqual(inspirationBoards(notes, 'Inspiration').map(note => note.id), ['F0000000-0000-0000-0000-000000000000', 'B0000000-0000-0000-0000-000000000000', '20000000-0000-0000-0000-000000000000']);
  assert.equal(primaryInspirationNote(notes.slice(0, 4), 'Inspiration')?.id, 'B0000000-0000-0000-0000-000000000000');
  assert.equal(primaryInspirationNote(notes, 'Inspiration', 'f0000000-0000-0000-0000-000000000000')?.id, 'F0000000-0000-0000-0000-000000000000');

  const primary = readBoard(body('Early', 'p'));
  const merged = mergeBoards({ ...primary, view: { yaw: 1, pitch: 0 } }, [readBoard(body('Late', 'q')), readBoard(body('Early', 'r'))]);
  assert.deepEqual(merged.entities.map(item => item.title), ['Early', 'Late']);
  assert.deepEqual(Object.keys(merged.media).sort(), ['p', 'q']);
  assert.deepEqual(merged.view, { yaw: 1, pitch: 0 });
});

test('the web globe files match the shared Inspiration board', () => {
  for (const name of ['globe.js', 'inspiration.css', 'inspiration.html', 'three.min.js']) {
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
