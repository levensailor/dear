import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { shareBody } from '../src/frontMatter.ts';
import { publishShare } from '../src/share.ts';

type Fixture = { name: string; body: string; shared: string };
const { notes } = JSON.parse(readFileSync(new URL('../../shared/share-fixtures.json', import.meta.url), 'utf8')) as { notes: Fixture[] };

test('a share link leaves front matter photos out, like the Mac and iPhone', () => {
  for (const note of notes) assert.equal(shareBody(note.body), note.shared, note.name);
});

test('publishShare saves the body without the Wish List photo', async () => {
  const saved: { fields: Record<string, { value: string | number }> }[] = [];
  const database = { saveRecords: async (record: { fields: Record<string, { value: string | number }> }) => { saved.push(record); } };
  const [item] = notes;
  await publishShare(database, { title: 'Kettle', body: item.body }, 'https://example.com');
  assert.equal(saved[0].fields.body.value, item.shared);
  assert.ok(!String(saved[0].fields.body.value).includes('data:image'));
});
