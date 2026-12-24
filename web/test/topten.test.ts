import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { noteKind } from '../src/cloudSchema.ts';
import { folderName } from '../src/library.ts';
import { isTopTenFolder, topTenBody, topTenEntries, topTenFileBase, topTenHeading, topTenMissing, topTenRoots, topTenSlots, topTenTopics, withTopTenEntry } from '../src/topten.ts';

type Fixtures = {
  topics: string[];
  bodies: { topic: string; entries: string[]; body: string }[];
  parse: { body: string; entries: string[] }[];
  headings: { topic: string; heading: string }[];
  missing: { existing: string[]; missing: string[] }[];
};
const shared = JSON.parse(readFileSync(new URL('../../shared/top10.json', import.meta.url), 'utf8')) as Fixtures;

test('the nine starter lists come from the shared file', () => {
  assert.deepEqual(topTenTopics, ['Comedies', 'Horror Movies', 'Christmas Movies', 'Actors', 'TV Series', 'Albums', 'Fast Food Restaurants', 'Books', 'Live Performances']);
  assert.deepEqual(topTenTopics, shared.topics);
});

test('seeding adds only the starter lists that are missing, so a reload or second add never duplicates', () => {
  for (const row of shared.missing) assert.deepEqual(topTenMissing(row.existing), row.missing);
  const seeded = topTenMissing([]);
  assert.deepEqual(topTenMissing(seeded), []);
  for (const topic of seeded) assert.deepEqual(topTenEntries(topTenBody(topic)), Array(topTenSlots).fill(''));
});

test('a list body is a heading and slots 1 to 10 on every client', () => {
  for (const row of shared.bodies) {
    assert.equal(topTenBody(row.topic, row.entries), row.body);
    assert.deepEqual(topTenEntries(row.body), row.entries);
  }
  for (const row of shared.parse) assert.deepEqual(topTenEntries(row.body), row.entries);
  for (const row of shared.headings) assert.equal(topTenHeading(row.topic), row.heading);
});

test('editing one slot inline keeps the others and the front matter', () => {
  const start = topTenBody('Albums');
  const first = withTopTenEntry(start, 'Albums', 0, '  Abbey Road ');
  const both = withTopTenEntry(first, 'Albums', 9, 'Kind of\nBlue');
  assert.deepEqual(topTenEntries(both), ['Abbey Road', '', '', '', '', '', '', '', '', 'Kind of Blue']);
  assert.equal(withTopTenEntry(both, 'Albums', 0, ''), topTenBody('Albums', ['', '', '', '', '', '', '', '', '', 'Kind of Blue']));
  assert.equal(withTopTenEntry(both, 'Albums', 10, 'Out of range'), both);
  const fronted = withTopTenEntry('---\ntags: [music]\n---\n\n# Albums\n\n1. Rumours\n', 'Albums', 1, 'Blue');
  assert.ok(fronted.startsWith('---\ntags: [music]\n---\n\n# Albums\n\n1. Rumours\n2. Blue\n3.\n'), fronted);
});

test('a new list for any topic lives in the Top 10 folder and stays out of All Notes', () => {
  assert.equal(topTenFileBase('Concerts / Festivals'), 'Concerts - Festivals');
  assert.equal(topTenFileBase('  '), 'Untitled');
  assert.deepEqual(topTenRoots(['Top 10', 'Top 10 2/Old', 'Top 100', 'Inbox']), ['Top 10', 'Top 10 2']);
  assert.ok(isTopTenFolder('Top 10', ['Top 10']));
  assert.ok(!isTopTenFolder('Top 10', []));
  assert.ok(!isTopTenFolder('Top 100', ['Top 100']));
  assert.equal(noteKind('Top 10/Concerts.md', topTenBody('Concerts')), 'topten');
  assert.equal(folderName('Top 10'), undefined, 'a person cannot make a plain folder with the integration name');
});
