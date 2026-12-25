import assert from 'node:assert/strict';
import test from 'node:test';
import fixtures from '../../shared/topten-social-fixtures.json' with { type: 'json' };
import {
  computeRankOff,
  computeTasteMatch,
  detectDuplicateTopTenItems,
  normalizeTopTenItem,
  rankOffShareText,
  shuffleChallengeItems,
  tasteMatchShareText,
} from '../src/toptenSocial.ts';

test('normalization matches shared fixtures', () => {
  for (const row of fixtures.normalize) {
    assert.equal(normalizeTopTenItem(row.input), row.expected, row.input);
  }
});

test('duplicate detection matches shared fixtures', () => {
  for (const row of fixtures.duplicates) {
    assert.deepEqual(detectDuplicateTopTenItems(row.items), row.duplicate);
  }
});

test('Rank-Off score and emoji grid match shared fixtures', () => {
  for (const row of fixtures.rankOff) {
    const result = computeRankOff(row.owner, row.friend);
    assert.equal(result.score, row.score, `${row.name} score`);
    assert.equal(result.emojiGrid, row.emojiGrid, `${row.name} grid`);
  }
});

test('Taste Match RBO_ext (p=0.9) and reasons match shared fixtures', () => {
  for (const row of fixtures.tasteMatch) {
    const result = computeTasteMatch(row.owner, row.friend, 0.9);
    assert.equal(result.percent, row.percent, `${row.name} percent`);
    assert.deepEqual(result.sharedTop3, row.sharedTop3, `${row.name} sharedTop3`);
    assert.equal(result.biggestGap?.item ?? null, row.biggestGapItem, `${row.name} biggestGap`);
    assert.equal(result.hotTake?.item ?? null, row.hotTakeItem, `${row.name} hotTake`);
    assert.equal(result.noOverlap, row.noOverlap, `${row.name} noOverlap`);
  }
});

test('share card text contains no item names and matches shared fixtures', () => {
  const s = fixtures.shareCard;
  assert.equal(rankOffShareText(s.topic, s.emojiGrid, s.score, s.token), s.expectedRankOff);
  assert.equal(tasteMatchShareText(s.topic, s.score), s.expectedTasteMatch);
});

test('shuffleChallengeItems never returns original or reversed order', () => {
  const items = ['A', 'B', 'C', 'D', 'E'];
  const rev = [...items].reverse();
  for (let i = 0; i < 30; i++) {
    const shuffled = shuffleChallengeItems(items);
    assert.notDeepEqual(shuffled, items);
    assert.notDeepEqual(shuffled, rev);
    assert.deepEqual([...shuffled].sort(), [...items].sort());
  }
});
