import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { conflictCopy, folderName, generalTags, inView, isIntegrationOwned, isReservedFolder, isTrashed, noteFileBase, noteFromFields } from '../src/library.ts';
import type { Note } from '../src/library.ts';

type Fixtures = {
  reservedFolders: { name: string; reserved: boolean }[];
  folderNames: { input: string; name: string | null }[];
  fileNames: { title: string; base: string }[];
  trashPaths: { path: string; trashed: boolean }[];
  conflictCopies: { body: string; copy: string }[];
  integrationOwned: { path: string; body: string; owned: string[]; integration: boolean }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/note-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

test('integration folder names are reserved the same as on the Mac and iPhone', () => {
  for (const row of fixtures.reservedFolders) assert.equal(isReservedFolder(row.name), row.reserved, row.name);
});

test('a typed folder name is cleaned or refused the same as on the Mac and iPhone', () => {
  for (const row of fixtures.folderNames) assert.equal(folderName(row.input), row.name ?? undefined, row.input);
});

test('a note title becomes the same file name as on the Mac and iPhone', () => {
  for (const row of fixtures.fileNames) assert.equal(noteFileBase(row.title), row.base, row.title);
});

test('only notes under the top-level _Trash folder are trashed', () => {
  for (const row of fixtures.trashPaths) assert.equal(isTrashed({ path: row.path } as Note), row.trashed, row.path);
});

test('a conflict copy retitles the first non-blank line the same as on the Mac and iPhone', () => {
  for (const row of fixtures.conflictCopies) assert.equal(conflictCopy(row.body), row.copy, JSON.stringify(row.body));
});

test('integration notes are recognized the same as on the Mac and iPhone', () => {
  for (const row of fixtures.integrationOwned) {
    assert.equal(isIntegrationOwned(noteFromFields(row.path, row.path, row.body, 1, false), row.owned), row.integration, `${row.path} ${row.owned.join(',')}`);
  }
});

test('skills and other integration notes stay out of All Notes, Pinned, To do, tags, and search', () => {
  const owned = ['Readwise'];
  const library = [
    noteFromFields('skill', 'Skills/review/SKILL.md', '# review\n\n#agents\n- [ ] check', 1, true),
    noteFromFields('skill2', 'Skills 2/deploy/SKILL.md', '# deploy\n\n#shared', 2, true),
    noteFromFields('gift', 'Gifts/Mom.md', '# Mom\n\n#shared\n- [ ] wrap', 3, true),
    noteFromFields('book', 'Readwise/Book.md', '# Book\n\n#shared\n- [ ] reread', 3, true),
    noteFromFields('song', 'Songs/Opener.md', '# Opener\n\n#shared', 4, false),
    noteFromFields('board', 'Sprint/Sprint.md', '# Sprint\n\n<!-- dear-kanban2 {} -->', 5, true),
    noteFromFields('mine', 'Recipes/Pasta.md', '# Pasta\n\n#shared\n- [ ] boil', 6, true),
  ];
  const ids = (filter: string, query = '') => library.filter(note => inView(note, filter, query, owned)).map(note => note.id);
  assert.deepEqual(ids('all'), ['mine']);
  assert.deepEqual(ids('pinned'), ['mine']);
  assert.deepEqual(ids('tasks'), ['mine']);
  assert.deepEqual(ids('tag:shared'), ['mine']);
  assert.deepEqual(ids('tag:agents'), []);
  assert.deepEqual(ids('all', 'review'), []);
  assert.deepEqual(generalTags(library, owned), ['shared']);
  assert.deepEqual(ids('folder:Skills'), ['skill']);
  assert.deepEqual(ids('folder:Gifts'), ['gift']);
  assert.deepEqual(ids('folder:Readwise'), ['book']);
  assert.deepEqual(ids('folder:Sprint'), ['board']);
});
