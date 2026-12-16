import assert from 'node:assert/strict';
import test from 'node:test';
import { addCard, addLane, boardBody, boardNoteID, deleteCard, freshBoard, mergeBodies, mergeBoards, moveCard, parseBoard } from '../src/kanban.ts';

test('every client uses the same note id for one board', async () => {
  assert.equal(await boardNoteID('Work'), await boardNoteID('work'));
  assert.notEqual(await boardNoteID('Work'), await boardNoteID('Home'));
});

test('a new board is one empty To do lane', () => {
  const board = freshBoard('LANE');
  assert.equal(board.lanes.length, 1);
  assert.equal(board.lanes[0].name, 'To do');
  assert.equal(board.lanes[0].cards.length, 0);
  const parsed = parseBoard(boardBody('Work', board));
  assert.equal(parsed?.name, 'Work');
  assert.equal(parsed?.board.lanes[0].id, 'LANE');
});

test('a card added on one device is not duplicated when that save comes back', () => {
  const lane = 'LANE';
  const local = addCard(freshBoard(lane), lane, 'CARD');
  const echoed = parseBoard(boardBody('Work', local))!.board;
  const merged = mergeBoards(local, echoed);
  assert.equal(merged.lanes[0].cards.length, 1);
  assert.equal(merged.lanes[0].cards[0].id, 'CARD');
  assert.equal(merged.lanes[0].cards[0].title, 'task');
});

test('cards added on two devices both stay, and a deletion stays deleted', () => {
  const lane = 'LANE';
  const start = freshBoard(lane);
  const left = addCard(start, lane, 'A');
  const right = addCard(start, lane, 'B');
  const both = mergeBoards(left, right);
  assert.deepEqual(both.lanes[0].cards.map(card => card.id).sort(), ['A', 'B']);
  const removed = deleteCard(both, 'A');
  const stale = mergeBoards(both, removed);
  assert.deepEqual(stale.lanes[0].cards.map(card => card.id), ['B']);
});

test('the same card keeps the newer edit, and a tied move keeps the higher order', () => {
  const lane = 'LANE';
  let board = addCard(freshBoard(lane), lane, 'A');
  board = addCard(board, lane, 'B');
  const moved = moveCard(board, 'B', lane, 0);
  const merged = mergeBoards(board, moved);
  const order = [...merged.lanes[0].cards].sort((a, b) => a.order - b.order).map(card => card.id);
  assert.deepEqual(order, ['B', 'A']);
  const text = boardBody('Work', moved);
  assert.equal(mergeBodies(text, text), text);
});

test('a new lane is named Lane', () => {
  const board = addLane(freshBoard('LANE'), 'NEXT');
  assert.equal(board.lanes[1].name, 'Lane');
  assert.equal(board.lanes[1].id, 'NEXT');
});
