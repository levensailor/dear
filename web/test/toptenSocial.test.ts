import assert from 'node:assert/strict';
import test from 'node:test';
import fixtures from '../../shared/topten-social-fixtures.json' with { type: 'json' };
import {
  computeRankOff,
  computeTasteMatch,
  detectDuplicateTopTenItems,
  fetchTopTenOwnerResponses,
  fetchTopTenResults,
  hashTopTenKey,
  normalizeTopTenItem,
  publishTopTenChallenge,
  rankOffShareText,
  revokeTopTenChallenge,
  shuffleChallengeItems,
  tasteMatchShareText,
  type PublicCKDB,
} from '../src/toptenSocial.ts';

const challengeInput = { listID: 'list-1', title: 'Top 10 Concerts', items: ['Radiohead', 'Bjork', 'Robyn'], mode: 'rank_yours' as const };

test('publishTopTenChallenge returns the link only when CloudKit saved a record under that token', async () => {
  let saved = null as { recordType: string; recordName: string } | null;
  const db: PublicCKDB = {
    saveRecords: async record => {
      saved = record;
      return { records: [{ recordName: record.recordName, recordChangeTag: 'tag-1' }] };
    },
  };
  const result = await publishTopTenChallenge(db, challengeInput, 'https://my.dearnotes.app');
  assert.equal(saved!.recordType, 'DearTopTenChallenge');
  assert.equal(saved!.recordName, result.token);
  assert.equal(result.url, `https://my.dearnotes.app/?topten=${result.token}`);
});

test('owner key hash matches the shared fixture used by Swift and Python', async () => {
  assert.equal(await hashTopTenKey(fixtures.ownerKey.key), fixtures.ownerKey.hash);
});

test('publishTopTenChallenge saves only the hash of a fresh owner key on the challenge', async () => {
  let fields = {} as Record<string, { value: unknown }>;
  const db: PublicCKDB = {
    saveRecords: async record => {
      fields = record.fields;
      return { records: [{ recordName: record.recordName }] };
    },
  };
  const result = await publishTopTenChallenge(db, challengeInput);
  assert.match(result.ownerKey, /^[0-9a-f]{64}$/);
  assert.equal(fields.ownerKeyHash.value, await hashTopTenKey(result.ownerKey));
  assert.ok(!JSON.stringify(fields).includes(result.ownerKey), 'the owner key itself never goes to CloudKit');
});

test('fetchTopTenOwnerResponses sends the owner key as a header, not in the URL', async () => {
  const ownerKey = 'c'.repeat(64);
  let seen = null as { url: string; key: string | null } | null;
  const fetcher = (async (url: string, init?: RequestInit) => {
    seen = { url, key: new Headers(init?.headers).get('X-Dear-Owner-Key') };
    return new Response(JSON.stringify({ state: 'ready', responses: [
      { id: 'r1', displayName: 'Sam', order: ['A', 'B', 'C'], score: 50, created: 1 },
      { id: 'r2', displayName: 'Alex', order: ['C', 'B', 'A'], score: 20, created: 2 },
    ] }), { status: 200 });
  }) as typeof fetch;
  const result = await fetchTopTenOwnerResponses('11111111-2222-3333-4444-555555555555', ownerKey, fetcher);
  assert.equal(seen!.key, ownerKey);
  assert.ok(!seen!.url.includes(ownerKey));
  assert.equal(result.state, 'ready');
  assert.deepEqual(result.state === 'ready' && result.responses.map(r => r.displayName), ['Alex', 'Sam']);

  const denied = await fetchTopTenOwnerResponses('11111111-2222-3333-4444-555555555555', ownerKey,
    (async () => new Response(JSON.stringify({ state: 'unauthorized' }), { status: 403 })) as typeof fetch);
  assert.deepEqual(denied, { state: 'unauthorized' });
});

test('fetchTopTenResults sends the viewer key as a header', async () => {
  const viewerKey = 'd'.repeat(64);
  let key = null as string | null;
  const fetcher = (async (_url: string, init?: RequestInit) => {
    key = new Headers(init?.headers).get('X-Dear-Viewer-Key');
    return new Response(JSON.stringify({ state: 'unauthorized' }), { status: 403 });
  }) as typeof fetch;
  assert.deepEqual(await fetchTopTenResults('11111111-2222-3333-4444-555555555555', 'r1', viewerKey, fetcher), { state: 'unauthorized' });
  assert.equal(key, viewerKey);
});

test('publishTopTenChallenge rejects when CloudKit resolves with a refused record (record type missing in Production)', async () => {
  const db: PublicCKDB = {
    saveRecords: async record => ({
      records: [],
      hasErrors: true,
      errors: [Object.assign(new Error('Did not find record type: DearTopTenChallenge'), { serverErrorCode: 'NOT_FOUND', recordName: record.recordName })],
    }),
  };
  await assert.rejects(publishTopTenChallenge(db, challengeInput), /Did not find record type/);
});

test('publishTopTenChallenge rejects when the save response has no record for the token', async () => {
  const db: PublicCKDB = { saveRecords: async () => ({ records: [{ recordName: 'someone-else' }] }) };
  await assert.rejects(publishTopTenChallenge(db, challengeInput), /did not save/);
});

test('revokeTopTenChallenge rejects when CloudKit refuses the update', async () => {
  const db: PublicCKDB = { saveRecords: async record => ({ records: [{ recordName: record.recordName, serverErrorCode: 'ACCESS_DENIED' }] }) };
  await assert.rejects(revokeTopTenChallenge(db, '11111111-2222-3333-4444-555555555555'), /did not save/);
});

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
