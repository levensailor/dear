import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { linkFromFields } from '../src/cloudSchema.ts';
import { integrationSorts, isAscending, orderTitles, readFolderSorts, readSortDirection, saveFolderSorts, saveSortDirection, sortByDirection, sortDirections, sortIntegrationNotes } from '../src/integrationSort.ts';
import { noteFromFields, type Note } from '../src/library.ts';

const note = (id: string, title: string, modified: number, pinned = false): Note => noteFromFields(id, `GitHub/${title}.md`, `# ${title}\n`, modified, pinned);
const jar = () => {
  const items = new Map<string, string>();
  return { getItem: (key: string) => items.get(key) ?? null, setItem: (key: string, value: string) => { items.set(key, value); } };
};

test('the web offers the Mac sort options with the same labels', () => {
  const swift = readFileSync(new URL('../../Dear/Integrations/Integrations.swift', import.meta.url), 'utf8');
  assert.match(swift, /case lastUpdated, modified, created, title\n/);
  for (const item of integrationSorts) assert.ok(swift.includes(`case .${item.id}: "${item.title}"`), `Swift title for ${item.id}`);
  const theme = readFileSync(new URL('../../Dear/Model/Theme.swift', import.meta.url), 'utf8');
  assert.ok(theme.includes('case newestFirst, oldestFirst'));
  assert.ok(theme.includes(`self == .newestFirst ? "${sortDirections[0].title}" : "${sortDirections[1].title}"`));
});

test('titles default to A to Z and dates follow the default direction', () => {
  assert.equal(isAscending({ sort: 'title' }, 'newestFirst'), true);
  assert.equal(isAscending({ sort: 'lastUpdated' }, 'newestFirst'), false);
  assert.equal(isAscending({ sort: 'created' }, 'oldestFirst'), true);
  assert.equal(isAscending({ sort: 'modified', ascending: false }, 'oldestFirst'), false);
  assert.deepEqual(orderTitles('title'), { ascending: 'A to Z', descending: 'Z to A' });
  assert.deepEqual(orderTitles('created'), { ascending: 'Oldest First', descending: 'Newest First' });
});

test('integration notes sort by link dates, keep pins on top, and fall back to the modified date', () => {
  const a = note('A', 'alpha', 300);
  const b = note('B', 'Beta', 100);
  const c = note('C', 'charlie', 200);
  const pinned = note('P', 'pinned', 1, true);
  const links = new Map([['A', { created: 10, updated: 20 }], ['B', { created: 30, updated: 900 }]]);
  const ids = (list: Note[]) => list.map(item => item.id);
  assert.deepEqual(ids(sortIntegrationNotes([a, b, c, pinned], { sort: 'lastUpdated' }, 'newestFirst', links)), ['P', 'B', 'C', 'A']);
  assert.deepEqual(ids(sortIntegrationNotes([a, b, c, pinned], { sort: 'created' }, 'oldestFirst', links)), ['P', 'A', 'B', 'C']);
  assert.deepEqual(ids(sortIntegrationNotes([a, b, c, pinned], { sort: 'modified' }, 'newestFirst', links)), ['P', 'A', 'C', 'B']);
  assert.deepEqual(ids(sortIntegrationNotes([c, b, a, pinned], { sort: 'title' }, 'oldestFirst', links)), ['P', 'A', 'B', 'C']);
  assert.deepEqual(ids(sortIntegrationNotes([a, b, c, pinned], { sort: 'title', ascending: false }, 'newestFirst', links)), ['P', 'C', 'B', 'A']);
});

test('other lists stay pinned first and flip with the default direction', () => {
  const list = [note('A', 'a', 1), note('B', 'b', 3), note('P', 'p', 2, true)];
  assert.deepEqual([...list].sort(sortByDirection('newestFirst')).map(item => item.id), ['P', 'B', 'A']);
  assert.deepEqual([...list].sort(sortByDirection('oldestFirst')).map(item => item.id), ['P', 'A', 'B']);
});

test('folder choices and the default direction are kept in this browser', () => {
  const storage = jar();
  assert.equal(readSortDirection(storage), 'newestFirst');
  saveSortDirection(storage, 'oldestFirst');
  assert.equal(readSortDirection(storage), 'oldestFirst');
  saveFolderSorts(storage, { GitHub: { sort: 'title', ascending: false }, Skills: { sort: 'created' } });
  assert.deepEqual(readFolderSorts(storage), { GitHub: { sort: 'title', ascending: false }, Skills: { sort: 'created' } });
  storage.setItem('dear.integrationSorts', JSON.stringify({ GitHub: { sort: 'stars' }, Dev: { sort: 'modified', ascending: 'yes' } }));
  assert.deepEqual(readFolderSorts(storage), { Dev: { sort: 'modified' } });
  storage.setItem('dear.integrationSorts', 'not json');
  assert.deepEqual(readFolderSorts(storage), {});
  assert.equal(readSortDirection(undefined), 'newestFirst');
});

test('link records bring the repository dates the Mac writes', () => {
  const link = linkFromFields('link-abc', { fullName: { value: 'me/repo' }, created: { value: 1700000000000 }, updated: { value: 1760000000000 } });
  assert.equal(link?.created, 1700000000000);
  assert.equal(link?.updated, 1760000000000);
  const bare = linkFromFields('link-abc', { fullName: { value: 'me/repo' }, created: { value: 'soon' } });
  assert.equal(bare && 'created' in bare, false);
});
