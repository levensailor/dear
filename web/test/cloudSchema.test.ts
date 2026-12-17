import assert from 'node:assert/strict';
import test from 'node:test';
import { emptySnapshot, fetchNotes, saveNote, saveNoteCompanions, type PrivateDatabase } from '../src/cloud.ts';
import { applyStatements, cardFields, linkRecordName, mergeCloudCards, noteSaveFields } from '../src/cloudSchema.ts';
import { projectsToAdd, type RemoteProject } from '../src/hostProjects.ts';
import { addCard, boardBody, deleteCard, freshBoard, parseBoard } from '../src/kanban.ts';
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

test('a card moved on one device stays in one lane', () => {
  const body = boardBody('Work', { lanes: [
    { id: 'A', name: 'Now', order: 0, rev: 1, cards: [{ id: 'card', title: 'task', text: '', order: 0, rev: 1 }] },
    { id: 'B', name: 'Next', order: 1, rev: 1, cards: [] },
  ], deleted: [] });
  const moved = parseBoard(mergeCloudCards(body, [{ id: 'card', boardId: 'BOARD', lane: 'B', title: 'task', text: '', order: 0, rev: 2 }]))!;
  assert.equal(moved.board.lanes.find(lane => lane.id === 'A')?.cards.length, 0);
  assert.equal(moved.board.lanes.find(lane => lane.id === 'B')?.cards.length, 1);
});

test('a card deleted on one device stays deleted when its record comes back', () => {
  const body = boardBody('Work', { lanes: [{ id: 'A', name: 'Now', order: 0, rev: 1, cards: [] }], deleted: [{ id: 'card', rev: 2 }] });
  const next = parseBoard(mergeCloudCards(body, [{ id: 'card', boardId: 'BOARD', lane: 'A', title: 'task', text: '', order: 0, rev: 2 }]))!;
  assert.equal(next.board.lanes[0].cards.length, 0);
});

test('cards added on the note and on a card record both stay', () => {
  const body = boardBody('Work', { lanes: [{ id: 'A', name: 'Now', order: 0, rev: 1, cards: [{ id: 'A', title: 'from mac', text: '', order: 0, rev: 1 }] }], deleted: [] });
  const next = parseBoard(mergeCloudCards(body, [{ id: 'B', boardId: 'BOARD', lane: 'A', title: 'from web', text: '', order: 1, rev: 1 }]))!;
  assert.deepEqual(next.board.lanes[0].cards.map(card => card.id).sort(), ['A', 'B']);
});

test('a kanban save writes each live card and removes a deleted one', async () => {
  let board = addCard(freshBoard('LANE'), 'LANE', 'KEEP');
  board = deleteCard(addCard(board, 'LANE', 'DROP'), 'DROP');
  const body = boardBody('Work', board);
  const note = noteFromFields('BOARD', 'Work/Work.md', body, 1, false);
  const saved: { recordName?: string; recordType?: string; fields?: Record<string, { value: unknown; type?: string }> }[] = [];
  const removed: string[] = [];
  const database = {
    async saveRecords(record: { recordName?: string; recordType?: string; fields?: Record<string, { value: unknown; type?: string }> }) {
      saved.push(record);
      return { records: [] };
    },
    async deleteRecords(records: { recordName: string }[]) {
      removed.push(...records.map(record => record.recordName));
      return { records: [] };
    },
  } as unknown as PrivateDatabase;
  await saveNoteCompanions(database, note, body);
  const card = saved.find(record => record.recordName === 'KEEP');
  assert.equal(card?.recordType, 'KanbanCard');
  assert.equal(card?.fields?.order.type, 'DOUBLE');
  assert.equal(card?.fields?.rev.type, 'INT64');
  assert.equal((card?.fields?.board.value as { recordName?: string }).recordName, 'BOARD');
  assert.deepEqual(removed, ['DROP']);
  assert.equal(cardFields({ id: 'KEEP', boardId: 'BOARD', lane: 'LANE', title: 'task', text: '', order: 0, rev: 1 }).rev.type, 'INT64');
});

test('a statement does not replace the typed amount', () => {
  const body = accountBody({ name: 'Water', provider: 'City', account: '1', signin: '', autopay: false, bill: '12.00' }, '2026-01:10.00');
  const next = applyStatements(body, [{ id: 'ACCOUNT:2026-02', accountId: 'ACCOUNT', period: '2026-02', amount: 11, source: 'gmail' }]);
  assert.equal(enteredBill(next), '12.00');
  assert.match(next, /2026-02:11\.00/);
  assert.equal(applyStatements(body, [{ id: 'ACCOUNT:2026-03', accountId: 'ACCOUNT', period: '2026-03', amount: 99, source: 'entered' }]), body);
});
