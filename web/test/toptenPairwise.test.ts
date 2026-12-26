import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  PairwiseSession,
  applyPairwiseActions,
  insertMaxComparisons,
  moveTopTenSlot,
  padTopTen,
  rerankMaxComparisons,
  type PairwiseAction,
} from '../src/toptenPairwise.ts';

type Step = { action: PairwiseAction; left: string | null; right: string | null; comparison: number; maxComparisons: number };
type Case = {
  name: string;
  ranked?: string[];
  item?: string;
  items?: string[];
  mode?: 'insert' | 'rerank';
  actions: PairwiseAction[];
  steps: Step[];
  result: string[];
  done: boolean;
  stopped: boolean;
  skippedItem: boolean;
  comparison: number;
};
type Fixtures = {
  insertMax: { n: number; max: number }[];
  rerankMax: { n: number; max: number }[];
  insert: Case[];
  rerank: Case[];
  skip: Case[];
  undo: Case[];
  tooClose: Case[];
  stopEarly: Case[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/topten-pairwise-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

function sessionFor(row: Case, fallback: 'insert' | 'rerank'): PairwiseSession {
  const mode = row.mode ?? fallback;
  if (mode === 'insert') return PairwiseSession.insert(row.ranked ?? [], row.item ?? '');
  return PairwiseSession.rerank(row.items ?? []);
}

function replay(row: Case, fallback: 'insert' | 'rerank') {
  const session = sessionFor(row, fallback);
  for (const step of row.steps) {
    const before = session.view();
    assert.equal(before.left, step.left, `${row.name} left`);
    assert.equal(before.right, step.right, `${row.name} right`);
    assert.equal(before.comparison, step.comparison, `${row.name} comparison`);
    assert.equal(before.maxComparisons, step.maxComparisons, `${row.name} max`);
    applyPairwiseActions(session, [step.action]);
  }
  const end = session.view();
  assert.deepEqual(end.ranked, row.result, row.name);
  assert.equal(end.done, row.done, `${row.name} done`);
  assert.equal(end.stopped, row.stopped, `${row.name} stopped`);
  assert.equal(end.skippedItem, row.skippedItem, `${row.name} skipped`);
  assert.equal(end.comparison, row.comparison, `${row.name} end comparison`);
}

test('insert and merge comparison caps match the shared fixtures', () => {
  for (const row of fixtures.insertMax) assert.equal(insertMaxComparisons(row.n), row.max);
  for (const row of fixtures.rerankMax) assert.equal(rerankMaxComparisons(row.n), row.max);
  assert.equal(insertMaxComparisons(9), 4);
  assert.equal(rerankMaxComparisons(10), 25);
});

test('binary insertion matches the shared fixtures', () => {
  for (const row of fixtures.insert) replay(row, 'insert');
});

test('merge-sort re-rank matches the shared fixtures', () => {
  for (const row of fixtures.rerank) replay(row, 'rerank');
});

test('skip, undo, too close to call, and stopping early match the shared fixtures', () => {
  for (const row of fixtures.skip) replay(row, row.mode ?? 'insert');
  for (const row of fixtures.undo) replay(row, row.mode ?? 'insert');
  for (const row of fixtures.tooClose) replay(row, row.mode ?? 'insert');
  for (const row of fixtures.stopEarly) replay(row, row.mode ?? 'rerank');
});

test('padding and drag moves keep ten slots', () => {
  assert.deepEqual(padTopTen(['Alien', 'Aliens']), ['Alien', 'Aliens', '', '', '', '', '', '', '', '']);
  assert.deepEqual(moveTopTenSlot(['A', 'B', 'C'], 2, 0), ['C', 'A', 'B']);
  assert.deepEqual(moveTopTenSlot(['A', 'B', 'C'], 0, 9), ['A', 'B', 'C']);
});
