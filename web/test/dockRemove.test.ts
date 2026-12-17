import assert from 'node:assert/strict';
import test from 'node:test';
import { distanceOutside, nextArmed } from '../src/dockRemove.ts';

const lane = { left: 100, top: 20, right: 300, bottom: 400 };

test('dragging inside a lane does not count as leaving it', () => {
  assert.equal(distanceOutside({ x: 180, y: 200 }, [lane]), 0);
});

test('a sideways move into the next lane stays inside', () => {
  const next = { left: 320, top: 20, right: 520, bottom: 400 };
  assert.equal(distanceOutside({ x: 400, y: 200 }, [lane, next]), 0);
});

test('the space between lanes is shorter than the remove threshold', () => {
  const next = { left: 316, top: 20, right: 516, bottom: 400 };
  assert.ok(distanceOutside({ x: 308, y: 200 }, [lane, next]) < 65);
});

test('removal arms past 75px and stays armed until the pointer comes back inside 65px', () => {
  assert.equal(nextArmed(false, 74), false);
  assert.equal(nextArmed(false, 76), true);
  assert.equal(nextArmed(true, 70), true);
  assert.equal(nextArmed(true, 64), false);
});

test('a pull straight away from a lane is the distance to its edge', () => {
  assert.equal(distanceOutside({ x: 180, y: 490 }, [lane]), 90);
});
