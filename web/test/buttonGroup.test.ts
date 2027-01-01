import assert from 'node:assert/strict';
import test from 'node:test';
import { groupColumns } from '../src/buttonGroup.ts';

// ButtonGroupLayoutTests.swift checks the same numbers.
test('a button group keeps one row while every label fits', () => {
  assert.equal(groupColumns([50, 50, 50], 200, 6), 3);
  assert.equal(groupColumns([50, 50, 50], 162, 6), 3);
  assert.equal(groupColumns([150, 40, 40], 242, 6), 3);
  assert.equal(groupColumns([80], 40, 6), 1);
  assert.equal(groupColumns([], 300, 6), 1);
});

test('a longer list wraps into even columns with balanced rows', () => {
  assert.equal(groupColumns(Array(9).fill(120), 640, 6), 5);
  assert.equal(groupColumns(Array(9).fill(180), 760, 6), 3);
  assert.equal(groupColumns(Array(8).fill(140), 760, 6), 4);
  assert.equal(groupColumns([50, 50, 50], 161, 6), 2);
  assert.equal(groupColumns([190, 90, 90, 190, 80], 300, 6), 1);
});
