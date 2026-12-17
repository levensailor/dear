import assert from 'node:assert/strict';
import test from 'node:test';
import { emptySnapshot, fetchNotes, saveNote, type PrivateDatabase } from '../src/cloud.ts';
import { applyStatements, linkRecordName, mergeCloudCards, noteSaveFields } from '../src/cloudSchema.ts';
import { projectsToAdd, type RemoteProject } from '../src/hostProjects.ts';
import { boardBody } from '../src/kanban.ts';
import { accountBody, enteredBill, noteFromFields } from '../src/library.ts';

const signal = () => new AbortController().signal;

test('a note save includes the list fields and keeps the body', async () => {
  const body = '# App\n\nHello from the note.\n\n<!-- dear-repo {"fullName":"acme/app","stars":1} -->\n';
  const note = noteFromFields('ID', 'GitHub/App.md', body, 5, true);
  let saved: { recordType?: string; fields?: Record<string, { value: unknown }> } | undefined;
  const database = { async saveRecords(record: { recordType?: string; fields?: Record<string, { value: unknown }> }) {
    saved = record;
    return { records: [{ recordName: 'ID', recordChangeTag: 'tag' }] };
  } } as PrivateDatabase;
  const result = await saveNote(database, note, body, 5);
  assert.equal(saved?.recordType, 'Note');
  assert.equal(saved?.fields?.title.value, 'App');
  assert.equal(saved?.fields?.folder.value, 'GitHub');
  assert.equal(saved?.fields?.kind.value, 'repo');
  assert.equal(saved?.fields?.repoFullName.value, 'acme/app');
  assert.equal(saved?.fields?.repoHost.value, 'github');
  assert.equal(saved?.fields?.trashed.value, 0);
  assert.equal(saved?.fields?.pinned.value, 1);
  assert.equal(String(saved?.fields?.body.value).includes('Hello from the note.'), true);
  assert.equal(result.kind, 'repo');
  assert.equal(noteSaveFields(note, body).snippet.value, 'Hello from the note.');
});

test('a repository fetch adopts an ExternalLink instead of creating a second note', async () => {
  const database = { async fetchRecordZoneChanges() {
    return { zones: [{ records: [{
      recordName: linkRecordName('ABC'), recordType: 'ExternalLink',
      fields: { fullName: { value: 'acme/app' }, host: { value: 'github' }, hidden: { value: 0 }, kind: { value: 'github' }, note: { value: { recordName: 'ABC' } } },
    }], syncToken: 'done' }] };
  } };
  const snapshot = await fetchNotes(database, emptySnapshot(), signal());
  assert.equal(snapshot.notes.size, 0);
  assert.equal(snapshot.links?.get(linkRecordName('ABC'))?.fullName, 'acme/app');
  const project = { id: '1', name: 'app', fullName: 'acme/app', url: '', detail: '', host: 'github', stars: 0, forks: 0, visibility: '', homepage: '', namespace: '', role: '', issues: 0, mergeRequests: 0, pipeline: '', created: '' } satisfies RemoteProject;
  assert.deepEqual(projectsToAdd([], [project], [...(snapshot.links?.values() ?? [])]), []);
});

test('a kanban card merges by id and a newer revision wins', () => {
  const body = boardBody('Work', { lanes: [{ id: 'lane', name: 'Now', order: 1, rev: 1, cards: [{ id: 'card', title: 'task', text: '', order: 1, rev: 1 }] }], deleted: [] });
  const newer = mergeCloudCards(body, [{ id: 'card', boardId: 'BOARD', lane: 'lane', title: 'renamed', text: 'detail', order: 2, rev: 2 }]);
  assert.match(newer, /renamed/);
  assert.equal(mergeCloudCards(newer, [{ id: 'card', boardId: 'BOARD', lane: 'lane', title: 'old', text: '', order: 1, rev: 1 }]), newer);
});

test('a statement does not replace the typed amount', () => {
  const body = accountBody({ name: 'Water', provider: 'City', account: '1', signin: '', autopay: false, bill: '12.00' }, '2026-01:10.00');
  const next = applyStatements(body, [{ id: 'ACCOUNT:2026-02', accountId: 'ACCOUNT', period: '2026-02', amount: 11, source: 'gmail' }]);
  assert.equal(enteredBill(next), '12.00');
  assert.match(next, /2026-02:11\.00/);
  assert.equal(applyStatements(body, [{ id: 'ACCOUNT:2026-03', accountId: 'ACCOUNT', period: '2026-03', amount: 99, source: 'entered' }]), body);
});
