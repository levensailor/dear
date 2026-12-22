import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { parseGitHubRepo, parseGitLabProject, projectsToAdd, repoNoteBody, type RemoteProject } from '../src/hostProjects.ts';
import { noteFromFields } from '../src/library.ts';
import { chosenProjects, draftFrom, editedEntry, emptyEntry, encodeSelectionBook, mergeEntry, parseEntry, parseSelectionBook, selectionFor, type SelectionEntry } from '../src/repoSelection.ts';

type Fixtures = {
  merges: { name: string; local: unknown; remote: unknown; merged: unknown }[];
  payloads: { valid: boolean; payload: string }[];
};
const fixtures = JSON.parse(readFileSync(new URL('../../shared/repo-selection-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const entry = (value: unknown) => value === null ? undefined : parseEntry(value);

test('merging follows the same rules as the Mac and iPhone', () => {
  assert.ok(fixtures.merges.length);
  for (const row of fixtures.merges) {
    assert.deepEqual(mergeEntry(entry(row.local), entry(row.remote)), entry(row.merged), row.name);
  }
});

test('the private selection record accepts what the Mac writes and rejects anything else', () => {
  for (const row of fixtures.payloads) {
    if (row.valid) {
      const book = parseSelectionBook(row.payload);
      assert.deepEqual(parseSelectionBook(encodeSelectionBook(book)), book);
    } else {
      assert.throws(() => parseSelectionBook(row.payload), row.payload);
    }
  }
});

function project(id: string, fullName: string, extra: Partial<RemoteProject> = {}): RemoteProject {
  return {
    id, name: fullName.split('/')[1], fullName, url: `https://github.com/${fullName}`, detail: '', host: 'github',
    stars: 0, forks: 0, visibility: 'public', homepage: '', namespace: '', role: '', issues: 0, mergeRequests: 0,
    pipeline: '', created: '', owner: fullName.split('/')[0], ...extra,
  };
}

const remote = [
  project('1', 'jeff/notes'),
  project('2', 'jeff/site'),
  project('3', 'jeff/old', { archived: true }),
  project('4', 'acme/widget', { ownerKind: 'organization' }),
  project('5', 'jeff/fork-of-x', { fork: true }),
];

test('two repositories chosen on the Mac with "add new automatically" off get two notes, not one per repository', () => {
  const mac: SelectionEntry = {
    host: 'github', origin: '',
    autoInclude: { value: false, modified: 0 },
    repos: { '1': { on: true, modified: 0 }, '2': { on: true, modified: 0 }, '3': { on: false, modified: 0 }, '4': { on: false, modified: 0 }, '5': { on: false, modified: 0 } },
  };
  assert.deepEqual(projectsToAdd([], remote, [], mac).map(item => item.fullName), ['jeff/notes', 'jeff/site']);
  const fresh = project('6', 'jeff/new-one');
  assert.deepEqual(projectsToAdd([], [...remote, fresh], [], mac).map(item => item.fullName), ['jeff/notes', 'jeff/site']);
});

test('without a shared choice every repository is added, as on a new Mac integration', () => {
  assert.equal(projectsToAdd([], remote).length, remote.length);
});

test('a repository removed on the Mac stays out because its note is in the Trash', () => {
  const trashed = noteFromFields('T', '_Trash/notes.md', repoNoteBody(remote[0]), 1, false);
  const all: SelectionEntry = emptyEntry('github');
  assert.deepEqual(projectsToAdd([trashed], remote, [], all).map(item => item.id), ['2', '3', '4', '5']);
});

test('the personal, team, fork, and archived options hide the same repositories as on the Mac', () => {
  const options = (patch: Partial<SelectionEntry>): SelectionEntry => ({ ...emptyEntry('github'), ...patch });
  const ids = (selection: SelectionEntry, account = 'jeff') => chosenProjects(remote, selection, account).map(item => item.id);
  assert.deepEqual(ids(options({ ownership: { value: 'personal', modified: 1 } })), ['1', '2', '3', '5']);
  assert.deepEqual(ids(options({ ownership: { value: 'team', modified: 1 } })), ['4']);
  assert.deepEqual(ids(options({ includeForks: { value: false, modified: 1 }, includeArchived: { value: false, modified: 1 } })), ['1', '2', '4']);
  assert.deepEqual(ids(options({ ownership: { value: 'personal', modified: 1 } }), ''), [], 'an unknown account offers no personal repositories');
});

test('saving on the web stamps only what changed, and keeps on-screen checkboxes when "add new" changes', () => {
  const base: SelectionEntry = { host: 'github', origin: '', autoInclude: { value: true, modified: 5 }, repos: { '1': { on: true, modified: 5 } } };
  const draft = draftFrom(base, remote);
  draft.chosen.delete('2');
  const saved = editedEntry(base, emptyEntry('github'), draft, remote, 9000);
  assert.deepEqual(saved.repos['2'], { on: false, modified: 9000 });
  assert.deepEqual(saved.repos['1'], { on: true, modified: 5 });
  assert.equal(saved.repos['3'], undefined);
  assert.deepEqual(saved.autoInclude, { value: true, modified: 5 });

  const off = draftFrom(base, remote);
  off.autoInclude = false;
  const kept = editedEntry(base, emptyEntry('github'), off, remote, 9000);
  assert.deepEqual(kept.autoInclude, { value: false, modified: 9000 });
  for (const id of ['2', '3', '4', '5']) assert.deepEqual(kept.repos[id], { on: true, modified: 9000 }, id);
  assert.deepEqual(chosenProjects([...remote, project('6', 'jeff/new-one')], kept, 'jeff').map(item => item.id), ['1', '2', '3', '4', '5']);
});

test('a GitLab choice applies only to the server it was made for', () => {
  const book = parseSelectionBook('{"folders":{"GitLab":{"host":"gitlab","origin":"https://gitlab.com","repos":{}}}}');
  assert.ok(selectionFor(book, 'GitLab', 'gitlab', 'https://gitlab.com/'));
  assert.equal(selectionFor(book, 'GitLab', 'gitlab', 'https://gitlab.example.com'), undefined);
  assert.equal(selectionFor(book, 'GitLab', 'github'), undefined);
});

test('the host lists keep the owner, fork, and archived fields the Mac filters on', () => {
  const repo = parseGitHubRepo({ id: 4, name: 'x', full_name: 'Jeff/x', html_url: 'https://github.com/Jeff/x', owner: { login: 'Jeff', type: 'User' }, fork: true, archived: true });
  assert.equal(repo?.owner, 'Jeff');
  assert.equal(repo?.ownerKind, 'user');
  assert.equal(repo?.fork, true);
  assert.equal(repo?.archived, true);
  const gitlab = parseGitLabProject({ id: 7, path: 'w', path_with_namespace: 'acme/w', web_url: 'https://gitlab.com/acme/w', namespace: { name: 'Acme', path: 'acme', kind: 'group' }, forked_from_project: { id: 1 }, archived: false });
  assert.equal(gitlab?.owner, 'acme');
  assert.equal(gitlab?.ownerKind, 'group');
  assert.equal(gitlab?.fork, true);
  assert.equal(gitlab?.archived, false);
});
