import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { conflictCopy, folderName, isReservedFolder, isTrashed, noteFileBase } from '../src/library.ts';
import type { Note } from '../src/library.ts';

type Fixtures = {
  reservedFolders: { name: string; reserved: boolean }[];
  folderNames: { input: string; name: string | null }[];
  fileNames: { title: string; base: string }[];
  trashPaths: { path: string; trashed: boolean }[];
  conflictCopies: { body: string; copy: string }[];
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
