import assert from 'node:assert/strict';
import test from 'node:test';
import { emptySnapshot, fetchNotes, refreshNotes, saveCard, saveCompanion, saveNote, saveNoteCompanions, type PrivateDatabase } from '../src/cloud.ts';
import { applyStatements, cardFields, cardFromFields, linkRecordName, noteKind, noteSaveFields } from '../src/cloudSchema.ts';
import { projectsToAdd, type RemoteProject } from '../src/hostProjects.ts';
import { boardBody, freshDoc, type Card } from '../src/kanban/model.ts';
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

const card = (change: Partial<Card> = {}): Card => ({ id: 'CARD', board: 'BOARD', lane: 'LANE', rank: 'a0', title: 'task', text: '', rev: 1, trashed: 0, modified: 5, ...change });

test('a card record sends only the changed groups, with CloudKit types', () => {
  const moved = cardFields(card(), ['placement']);
  assert.deepEqual(Object.keys(moved).sort(), ['board', 'lane', 'modified', 'rank', 'rev']);
  assert.equal(moved.rev.type, 'INT64');
  assert.equal(moved.modified.type, 'TIMESTAMP');
  assert.equal((moved.board.value as { recordName?: string }).recordName, 'BOARD');
  assert.equal(cardFields(card(), ['trashed']).trashed.type, 'INT64');
  assert.deepEqual(Object.keys(cardFields(card())).sort(), ['board', 'lane', 'modified', 'rank', 'rev', 'text', 'title', 'trashed']);
});

test('a card record from an older client reads without a rank', () => {
  const read = cardFromFields('CARD', { board: { value: { recordName: 'board' } }, lane: { value: 'LANE' }, title: { value: 'old' }, order: { value: 2 }, rev: { value: 3 } }, 'tag');
  assert.deepEqual(read, { id: 'CARD', board: 'BOARD', lane: 'LANE', rank: '', title: 'old', text: '', rev: 3, trashed: 0, modified: 0, tag: 'tag' });
  assert.equal(cardFromFields('CARD', { lane: { value: 'LANE' }, rank: { value: 'not a key!' } })?.rank, '');
  assert.equal(noteKind('Work/Board.md', boardBody(freshDoc('Work'))), 'kanban');
});

test('the first read brings card, link, and statement records, because its token only returns later changes', async () => {
  const asked: string[][] = [];
  const database = { async fetchRecordZoneChanges([options]: { desiredRecordTypes: string[] }[]) {
    asked.push(options.desiredRecordTypes);
    return { zones: [{ syncToken: 'done', records: [
      { recordName: 'CARD', recordType: 'KanbanCard', recordChangeTag: 'tag', fields: { board: { value: { recordName: 'BOARD' } }, lane: { value: 'LANE' }, rank: { value: 'a0' }, title: { value: 'task' }, rev: { value: 1 } } },
    ] }] };
  } };
  const snapshot = await refreshNotes(database, emptySnapshot(), new AbortController().signal);
  assert.ok(asked[0].includes('KanbanCard') && asked[0].includes('ExternalLink') && asked[0].includes('Statement'));
  assert.equal(asked[0].includes('Attachment'), false);
  assert.equal(snapshot.cards?.get('CARD')?.tag, 'tag');
});

test('saving a board note no longer writes card records', async () => {
  const body = boardBody(freshDoc('Work', 'LANE'));
  const note = noteFromFields('BOARD', 'Work/Board.md', body, 1, false);
  const saved: string[] = [];
  const database = { async saveRecords(record: { recordType?: string }) { saved.push(record.recordType ?? ''); return { records: [] }; } } as unknown as PrivateDatabase;
  await saveNoteCompanions(database, note, body);
  assert.deepEqual(saved, []);
});

type Stored = { tag: string; type: string; fields: Record<string, { value: unknown }> };

/** Mirrors CloudKit JS: no change tag is a create, a tag is an update of the sent fields. */
function fakeCloud(seed: Record<string, Stored> = {}) {
  const rows = new Map(Object.entries(seed));
  const calls: string[] = [];
  let next = 1;
  const database = {
    async saveRecords(record: { recordName: string; recordType?: string; recordChangeTag?: string; fields?: Record<string, { value: unknown }> }) {
      const current = rows.get(record.recordName);
      if (!record.recordChangeTag) {
        calls.push(`create ${record.recordName}`);
        if (current) return { records: [], errors: [{ serverErrorCode: 'EXISTS', recordName: record.recordName }], hasErrors: true };
        const stored = { tag: `t${next++}`, type: record.recordType ?? '', fields: { ...record.fields } };
        rows.set(record.recordName, stored);
        return { records: [{ recordName: record.recordName, recordChangeTag: stored.tag }] };
      }
      calls.push(`update ${record.recordName} ${record.recordChangeTag}`);
      if (!current || current.tag !== record.recordChangeTag) return { records: [{ recordName: record.recordName, serverErrorCode: 'CONFLICT' }], hasErrors: true };
      current.fields = { ...current.fields, ...record.fields };
      current.tag = `t${next++}`;
      return { records: [{ recordName: record.recordName, recordChangeTag: current.tag }] };
    },
    async fetchRecords(id: string) {
      calls.push(`fetch ${id}`);
      const current = rows.get(id);
      return current ? { records: [{ recordName: id, recordChangeTag: current.tag, fields: current.fields }] } : { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] };
    },
    async deleteRecords(records: { recordName: string }[]) {
      for (const record of records) { calls.push(`delete ${record.recordName}`); rows.delete(record.recordName); }
      return { records: records.map(record => ({ recordName: record.recordName })) };
    },
    async fetchRecordZoneChanges() { return { zones: [] }; },
  } as unknown as PrivateDatabase;
  return { database, rows, calls };
}

test('a companion that already exists is updated with its current tag', async () => {
  const cloud = fakeCloud({ 'ACCOUNT:2026-02': { tag: 'old', type: 'Statement', fields: { amount: { value: 10 }, source: { value: 'gmail' } } } });
  const saved = await saveCompanion(cloud.database, { recordName: 'ACCOUNT:2026-02', recordType: 'Statement', fields: { amount: { value: 11, type: 'DOUBLE' } } }, { zoneName: 'Notes' });
  assert.deepEqual(cloud.calls, ['create ACCOUNT:2026-02', 'fetch ACCOUNT:2026-02', 'update ACCOUNT:2026-02 old']);
  assert.equal(saved?.recordChangeTag, 't1');
  assert.equal(cloud.rows.get('ACCOUNT:2026-02')?.fields.amount.value, 11);
  assert.equal(cloud.rows.get('ACCOUNT:2026-02')?.fields.source.value, 'gmail');
});

test('a stale tag reads the server tag and saves only the sent fields', async () => {
  const cloud = fakeCloud({ CARD: { tag: 'server', type: 'KanbanCard', fields: { title: { value: 'from mac' }, text: { value: 'keep' } } } });
  await saveCompanion(cloud.database, { recordName: 'CARD', recordType: 'KanbanCard', recordChangeTag: 'stale', fields: { title: { value: 'from web' } } }, { zoneName: 'Notes' });
  assert.deepEqual(cloud.calls, ['update CARD stale', 'fetch CARD', 'update CARD server']);
  assert.equal(cloud.rows.get('CARD')?.fields.title.value, 'from web');
  assert.equal(cloud.rows.get('CARD')?.fields.text.value, 'keep');
});

test('a companion that cannot save is logged and does not throw', async () => {
  const logged: string[] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => { logged.push(args.join(' ')); };
  try {
    const database = { async saveRecords() { return { records: [{ recordName: 'link-ID', serverErrorCode: 'ACCESS_DENIED' }] }; } } as unknown as PrivateDatabase;
    assert.equal(await saveCompanion(database, { recordName: 'link-ID', recordType: 'ExternalLink', fields: {} }), undefined);
  } finally {
    console.error = original;
  }
  assert.equal(logged.length, 1);
  assert.match(logged[0], /ExternalLink link-ID.*ACCESS_DENIED/);
});

test('saving a note twice updates its link and statement records instead of failing on create', async () => {
  const cloud = fakeCloud();
  const repo = noteFromFields('REPO', 'GitHub/App.md', '# App\n\n<!-- dear-repo {"fullName":"acme/app"} -->\n', 1, false);
  await saveNoteCompanions(cloud.database, repo, repo.body);
  await saveNoteCompanions(cloud.database, { ...repo, path: '_Trash/App.md' }, repo.body);
  assert.equal(cloud.rows.get(linkRecordName('REPO'))?.fields.hidden.value, 1);
  const account = accountBody({ name: 'Water', provider: 'City', account: '1', signin: '', autopay: false, bill: '12.00' }, '2026-01:10.00');
  const note = noteFromFields('ACCOUNT', 'Accounts/Water.md', account, 1, false);
  await saveNoteCompanions(cloud.database, note, account);
  await saveNoteCompanions(cloud.database, note, account.replace('2026-01:10.00', '2026-01:12.50'));
  assert.equal(cloud.rows.get('ACCOUNT:2026-01')?.fields.amount.value, 12.5);
});

test('a card move saved over a rename from another device keeps both', async () => {
  const cloud = fakeCloud({ CARD: { tag: 'server', type: 'KanbanCard', fields: { lane: { value: 'LANE' }, rank: { value: 'a0' }, title: { value: 'renamed' }, text: { value: '' }, rev: { value: 2 }, trashed: { value: 0 }, modified: { value: 9 }, board: { value: { recordName: 'BOARD' } } } } });
  const moved = card({ lane: 'DONE', rank: 'a1', rev: 2 });
  const result = await saveCard(cloud.database, moved, ['placement'], 'stale');
  assert.ok('card' in result);
  assert.deepEqual(cloud.calls, ['update CARD stale', 'fetch CARD', 'update CARD server']);
  const stored = cloud.rows.get('CARD')!.fields;
  assert.equal(stored.lane.value, 'DONE');
  assert.equal(stored.title.value, 'renamed');
  assert.equal(stored.rev.value, 3);
  if ('card' in result) assert.equal(result.card.title, 'renamed');
});

test('a new card is created, and a second device creating it updates instead', async () => {
  const cloud = fakeCloud();
  const first = await saveCard(cloud.database, card(), ['placement', 'title', 'text', 'trashed']);
  assert.ok('card' in first && first.card.tag === 't1');
  const second = await saveCard(cloud.database, card({ title: 'other' }), ['placement', 'title', 'text', 'trashed']);
  assert.ok('card' in second);
  assert.deepEqual(cloud.calls, ['create CARD', 'create CARD', 'fetch CARD', 'update CARD t1']);
  assert.equal(cloud.rows.get('CARD')?.fields.title.value, 'other');
});

test('a statement does not replace the typed amount', () => {
  const body = accountBody({ name: 'Water', provider: 'City', account: '1', signin: '', autopay: false, bill: '12.00' }, '2026-01:10.00');
  const next = applyStatements(body, [{ id: 'ACCOUNT:2026-02', accountId: 'ACCOUNT', period: '2026-02', amount: 11, source: 'gmail' }]);
  assert.equal(enteredBill(next), '12.00');
  assert.match(next, /2026-02:11\.00/);
  assert.equal(applyStatements(body, [{ id: 'ACCOUNT:2026-03', accountId: 'ACCOUNT', period: '2026-03', amount: 99, source: 'entered' }]), body);
});
