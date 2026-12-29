import assert from 'node:assert/strict';
import test from 'node:test';
import { absorbNote, clearLegacyCloudCookie, cloudKitConfig, cloudSessionFromMessage, cloudSessionStore, duplicateOf, duplicateRepoIDs, emptySnapshot, fetchNoteBodies, fetchNotes, fetchRecentNotes, overlayNotes, refreshNotes, signInAttemptFinished, zoneReplacesSave, type Database } from '../src/cloud.ts';
import { catalogNote, isIntegrationNote, matchesNote, noteFromFields, rangeIDs, trashPath } from '../src/library.ts';
import { openShare, shareExpiresField, shareOpenPath, shareURL } from '../src/share.ts';

const record = (id: string, path = 'Folder/Older.md') => ({ recordName: id, recordType: 'Note', fields: {
  path: { value: path }, body: { value: '# Earlier note\n\n#nested/topic\n\n- [ ] Follow up\n\n[[Later]]' },
  modified: { value: 1000 }, pinned: { value: 1 },
} });
const signal = () => new AbortController().signal;

test('reads all historical pages starting without a cursor, then applies incremental deletes', async () => {
  const tokens: (string | undefined)[] = [];
  const db: Database = { async fetchRecordZoneChanges([options]) {
    assert.equal(options.zoneID.zoneName, 'Notes');
    tokens.push(options.syncToken);
    if (!options.syncToken) return { zones: [{ records: [record('OLD')], moreComing: true, syncToken: 'page' }] };
    if (options.syncToken === 'page') return { zones: [{ records: [record('NEW', 'Folder/Newer.md')], syncToken: 'complete' }] };
    return { zones: [{ records: [{ recordName: 'NEW', deleted: true }], syncToken: 'updated' }] };
  } };
  const initial = await fetchNotes(db, emptySnapshot(), signal());
  const refreshed = await refreshNotes(db, initial, signal());
  assert.deepEqual(tokens, [undefined, 'page', 'complete']);
  assert.deepEqual([...initial.notes.keys()], ['OLD', 'NEW']);
  assert.deepEqual([...refreshed.notes.keys()], ['OLD']);
  assert.equal(refreshed.token, 'updated');
  const older = refreshed.notes.get('OLD')!;
  assert(matchesNote(older, 'tag:nested', 'Earlier'));
  assert(matchesNote(older, 'tasks', 'Follow'));
  assert(matchesNote(older, 'folder:Folder', ''));
  assert.deepEqual(older.links, ['later']);
  assert(!matchesNote(older, 'trash', ''));
});

test('zone errors and record errors never advance the snapshot', async () => {
  const before = { notes: new Map(), token: 'before' };
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    return { zones: [{ records: [record('OLD'), { recordName: 'BROKEN', serverErrorCode: 'INTERNAL_ERROR' }], syncToken: 'later' }] };
  } }, before, signal()), { serverErrorCode: 'INTERNAL_ERROR' });
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    return { zones: [{ serverErrorCode: 'ZONE_NOT_FOUND' }] };
  } }, before, signal()), { serverErrorCode: 'ZONE_NOT_FOUND' });
  assert.equal(before.token, 'before');
  assert.equal(before.notes.size, 0);
});

test('an expired cursor rebuilds from the start and a repeated page token fails', async () => {
  const before = { notes: new Map(), token: 'expired' };
  const rebuilt = await refreshNotes({ async fetchRecordZoneChanges([options]) {
    return options.syncToken ? { zones: [{ serverErrorCode: 'CHANGE_TOKEN_EXPIRED' }] } :
      { zones: [{ records: [record('OLD')], syncToken: 'new' }] };
  } }, before, signal());
  assert(rebuilt.notes.has('OLD'));
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    return { zones: [{ records: [], moreComing: true, syncToken: 'expired' }] };
  } }, before, signal()), /did not advance/);
});

test('cold sync publishes shells before the rest of a large page', async () => {
  const sizes: number[] = [];
  const keys: unknown[] = [];
  const records = Array.from({ length: 45 }, (_, i) => ({ recordName: 'N' + i, recordType: 'Note', fields: {
    path: { value: `Inbox/N${i}.md` }, modified: { value: i }, pinned: { value: 0 },
  } }));
  const db: Database = { async fetchRecordZoneChanges([options]) {
    keys.push(options.desiredKeys);
    assert.equal(options.zoneID.zoneName, 'Notes');
    return { zones: [{ records, syncToken: 'done' }] };
  } };
  const snap = await refreshNotes(db, emptySnapshot(), signal(), { onPage: page => { sizes.push(page.notes.size); } });
  assert.deepEqual(keys, [['path', 'modified', 'pinned', 'title', 'folder', 'kind', 'tags', 'trashed', 'snippet', 'repoHost', 'repoFullName',
    'note', 'fullName', 'host', 'hidden', 'externalID', 'created', 'updated', 'board', 'lane', 'rank', 'text', 'rev', 'parent', 'collapsed', 'color', 'offsetX', 'offsetY', 'floating',
    'fromNode', 'toNode', 'curveX', 'curveY', 'startMarker', 'endMarker', 'lineWidth', 'dashed', 'account', 'period', 'amount', 'source', 'config', 'value']]);
  assert.equal(sizes[0], 40);
  assert.equal(sizes.at(-1), 45);
  assert.equal(snap.complete, true);
  const shell = snap.notes.get('N0')!;
  assert.equal(shell.partial, true);
  assert.equal(shell.title, 'N0');
  assert.equal(shell.folder, 'Inbox');
  assert(matchesNote(shell, 'folder:Inbox', 'N0'));
  assert(!matchesNote(shell, 'tasks', ''));
});

test('incremental sync still requests full records', async () => {
  let keys: unknown;
  const db: Database = { async fetchRecordZoneChanges([options]) {
    keys = options.desiredKeys;
    return { zones: [{ records: [record('OLD')], syncToken: 'next' }] };
  } };
  const snap = await refreshNotes(db, { notes: new Map(), token: 'prev' }, signal());
  assert.equal(keys, undefined);
  assert.equal(snap.notes.get('OLD')?.partial, undefined);
  assert.equal(snap.notes.get('OLD')?.title, 'Earlier note');
});

test('a rejected shell request falls back to full records', async () => {
  let calls = 0;
  const db: Database = { async fetchRecordZoneChanges([options]) {
    calls++;
    if (options.desiredKeys) throw { serverErrorCode: 'BAD_REQUEST' };
    return { zones: [{ records: [record('OLD')], syncToken: 'done' }] };
  } };
  const snap = await refreshNotes(db, emptySnapshot(), signal());
  assert.equal(calls, 2);
  assert.equal(snap.notes.get('OLD')?.body.startsWith('# Earlier'), true);
});

test('a later shell does not discard note text already loaded', async () => {
  const db: Database = { async fetchRecordZoneChanges([options]) {
    if (!options.syncToken) return { zones: [{ records: [record('OLD')], moreComing: true, syncToken: 'page' }] };
    return { zones: [{ records: [{ recordName: 'OLD', recordType: 'Note', fields: {
      path: { value: 'Moved/Older.md' }, modified: { value: 2000 }, pinned: { value: 0 },
    } }], syncToken: 'done' }] };
  } };
  const snap = await fetchNotes(db, emptySnapshot(), signal(), { allowPartial: true, desiredKeys: ['path', 'modified', 'pinned'] });
  const note = snap.notes.get('OLD')!;
  assert.equal(note.body.startsWith('# Earlier'), true);
  assert.equal(note.path, 'Moved/Older.md');
  assert.equal(note.folder, 'Moved');
  assert.equal(note.modified, 2000);
  assert.equal(note.partial, undefined);
});

test('recent notes and pinned notes are queried without blocking the zone scan', async () => {
  const queries: string[] = [];
  const db: Database = {
    async fetchRecordZoneChanges() { throw new Error('unused'); },
    async performQuery(query) {
      queries.push(query.sortBy?.[0]?.fieldName ?? query.filterBy?.[0]?.fieldName ?? '');
      if (query.sortBy?.[0]?.fieldName === 'modified') return { records: [record('NEW', 'Inbox/New.md')] };
      if (query.sortBy) return { records: [] };
      return { records: [record('PIN', 'Inbox/Pin.md')] };
    },
  };
  const notes = await fetchRecentNotes(db, signal());
  assert.deepEqual(queries, ['modified', 'pinned', 'trashed']);
  assert.equal(notes.length, 2);
  const zone = { notes: new Map([['NEW', notes[0]]]), complete: false };
  const shown = overlayNotes(zone, notes);
  assert.equal(shown.size, 2);
  assert.equal(overlayNotes({ ...zone, complete: true }, notes).size, 1);
});

function repoCard(fullName: string, stars: number, ideas = '', host = '') {
  const gitlab = host === 'gitlab' ? ',"host":"gitlab"' : '';
  return `# api\n\n<https://github.com/${fullName}>\n\n## Ideas\n\n${ideas}\n## In progress\n\n\n## Next\n\n<!-- dear-repo {"fullName":"${fullName}","stars":${stars}${gitlab}} -->\n`;
}

test('a GitHub or GitLab repository already on this device is not fetched again', () => {
  const older = noteFromFields('A', 'GitHub/api.md', repoCard('acme/api', 1), 1_000, false);
  const newer = noteFromFields('B', 'GitHub/api 2.md', repoCard('acme/api', 4), 5_000, false);
  const notes = new Map([[older.id, older]]);
  assert.equal(duplicateOf(notes.values(), newer)?.id, 'A');
  absorbNote(notes, newer);
  assert.deepEqual([...notes.keys()], ['A']);
  const swapped = new Map([[newer.id, newer]]);
  absorbNote(swapped, older);
  assert.deepEqual([...swapped.keys()], ['A']);
  const written = noteFromFields('B', 'GitHub/api 2.md', repoCard('acme/api', 4, 'ship it'), 5_000, false);
  const kept = new Map([[older.id, older]]);
  absorbNote(kept, written);
  assert.deepEqual([...kept.keys()], ['B']);
  const shown = overlayNotes({ notes: new Map([['B', newer], ['A', older]]), complete: true }, []);
  assert.deepEqual([...shown.keys()], ['A']);
  const shells = overlayNotes({
    notes: new Map([['A', catalogNote('A', 'GitHub/api.md', 1_000, false)], ['B', catalogNote('B', 'GitHub/api 2.md', 5_000, false)]]),
    complete: true,
  }, [older, newer]);
  assert.deepEqual([...shells.keys()], ['A']);
  const gitlab = noteFromFields('G', 'GitLab/api.md', repoCard('acme/api', 1, '', 'gitlab'), 1_000, false);
  assert.equal(duplicateOf([older], gitlab), undefined);
  const one = noteFromFields('C', 'Inbox/Hello.md', '# Hello\n\nOne\n', 1, false);
  const two = noteFromFields('D', 'Inbox/Hello 2.md', '# Hello\n\nTwo\n', 2, false);
  assert.equal(duplicateOf([one], two), undefined);
  const filled = noteFromFields('E', 'GitHub/api.md', repoCard('acme/api', 1, 'one'), 1_000, false);
  const also = noteFromFields('F', 'GitHub/api 2.md', repoCard('acme/api', 1, 'two'), 2_000, false);
  assert.equal(duplicateOf([filled], also), undefined);
  const life = (id: string, path: string, modified: number) => noteFromFields(id, path, repoCard('acme/lifeos', 1), modified, false);
  const copies = [life('C', 'GitHub/lifeos 3.md', 3_000), life('A', 'GitHub/lifeos.md', 1_000), life('B', 'GitHub/lifeos 2.md', 2_000)];
  assert.deepEqual(duplicateRepoIDs(copies).sort(), ['B', 'C']);
  const lifeos = overlayNotes({ notes: new Map(copies.map(note => [note.id, note])), complete: true }, []);
  assert.deepEqual([...lifeos.keys()], ['A']);
});

test('a renamed note already on this device is not fetched again as a second note', () => {
  const local = noteFromFields('LOCAL', 'Inbox/Grocery.md', '# Grocery\n\nMilk\n', 5_000, false);
  const created = noteFromFields('CLOUD', 'Inbox/Shopping.md', '# Shopping\n\nMilk\n', 1_000, false);
  const notes = new Map([[local.id, local]]);
  assert.equal(duplicateOf(notes.values(), created)?.id, 'LOCAL');
  absorbNote(notes, created);
  assert.deepEqual([...notes.keys()], ['LOCAL']);
  const renamed = noteFromFields('CLOUD', 'Inbox/Grocery.md', '# Grocery\n\nMilk and eggs\n', 9_000, false);
  absorbNote(notes, renamed);
  assert.deepEqual([...notes.keys()], ['CLOUD']);
  assert.equal(notes.get('CLOUD')?.title, 'Grocery');
});

test('a newer zone copy replaces a cached save', () => {
  const saved = noteFromFields('OLD', 'Folder/Older.md', 'local', 5_000, false, 't1');
  const remote = noteFromFields('OLD', 'Folder/Older.md', 'remote', 9_000, false, 't2');
  const shown = overlayNotes({ notes: new Map([['OLD', remote]]), complete: true }, [saved], [saved]);
  assert.equal(shown.get('OLD')?.body, 'remote');
  assert.equal(zoneReplacesSave(remote, saved), true);
});

test('a stale zone copy does not replace a logo just saved in this tab', () => {
  const saved = noteFromFields('SKILL', 'Skills/Review.md', '---\nicon: lightbulb\n---\n# Review\n', 9_000, false, 't2');
  const remote = noteFromFields('SKILL', 'Skills/Review.md', '---\nname: review\n---\n# Review\n', 1_000, false, 't1');
  const shown = overlayNotes({ notes: new Map([['SKILL', remote]]), complete: true }, [], [saved]);
  assert.equal(shown.get('SKILL')?.body, saved.body);
  assert.equal(zoneReplacesSave(remote, saved), false);
});

test('integration notes stay out of All Notes and share links expire', () => {
  const note = noteFromFields('S', 'Skills/Review.md', '# Review', 1, false);
  assert.equal(isIntegrationNote(note, ['Skills']), true);
  assert.equal(isIntegrationNote(note, ['Work']), false);
  assert.equal(matchesNote(note, 'all', ''), true);
  const field = shareExpiresField(1_000);
  assert.equal(field.type, 'TIMESTAMP');
  assert.equal(field.value, 1_000 + 7 * 24 * 60 * 60 * 1000);
  assert.equal(shareURL('A B'), 'https://my.dearnotes.app/?share=A%20B');
  assert.equal(shareURL('t', 'https://preview.example/'), 'https://preview.example/?share=t');
});

test('a shared note opens through the server, which answers once', async () => {
  const calls: { url: string; init?: RequestInit }[] = [];
  const reply = (status: number, body: unknown): typeof fetch => async (url, init) => {
    calls.push({ url: String(url), init });
    return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
  };
  assert.deepEqual(await openShare('tok', reply(200, { state: 'ready', title: 'Groceries', body: '- Eggs' })), { title: 'Groceries', body: '- Eggs' });
  assert.equal(calls[0].url, shareOpenPath);
  assert.equal(calls[0].init?.method, 'POST');
  assert.deepEqual(JSON.parse(String(calls[0].init?.body)), { token: 'tok' });
  assert.equal(await openShare('tok', reply(404, { state: 'missing' })), 'missing');
  assert.equal(await openShare('tok', reply(410, { state: 'expired' })), 'expired');
  assert.equal(await openShare('tok', reply(410, { state: 'used' })), 'used');
  assert.equal(await openShare('tok', reply(503, { state: 'unavailable' })), 'unavailable');
  assert.equal(await openShare('tok', async () => { throw new TypeError('offline'); }), 'unavailable');
});

test('ordinary library filters do not read note bodies until there is a query', () => {
  const note = noteFromFields('PHOTO', 'Inbox/Photo.md', '# Photo\n\nA picture from the trail', 1, true);
  let bodyReads = 0;
  const watched = { ...note, get body() { bodyReads++; return note.body; } };
  assert.equal(matchesNote(watched, 'all', ''), true);
  assert.equal(matchesNote(watched, 'pinned', ''), true);
  assert.equal(matchesNote(watched, 'folder:Inbox', '  '), true);
  assert.equal(bodyReads, 0);
  assert.equal(matchesNote(watched, 'all', 'picture from the trail'), true);
});

test('sign-in clears the expired CloudKit cookie, including pieces split on a semicolon', () => {
  const writes: string[] = [];
  const jar = {
    cookie: 'iCloud.com.levensailor.dear=expired-token; fragment=from-token',
  };
  Object.defineProperty(jar, 'cookie', {
    get: () => 'iCloud.com.levensailor.dear=expired-token; fragment=from-token',
    set: (value: string) => { writes.push(value); },
  });
  clearLegacyCloudCookie('iCloud.com.levensailor.dear', jar, 'dearnotes.app');
  const expired = writes.filter(write => write.startsWith('iCloud.com.levensailor.dear=;'));
  assert.ok(expired.some(write => write.includes('dearnotes.app; path=')));
  assert.ok(expired.some(write => write.includes('path=/')));
  assert.ok(writes.some(write => write.startsWith('fragment=;')));
});

test('CloudKit config keeps the session out of the cookie store', () => {
  const config = cloudKitConfig('token', 'development', 'iCloud.com.levensailor.dear');
  assert.equal(Object.hasOwn(config, 'authTokenStore'), false);
  config.services.authTokenStore.putToken('iCloud.com.levensailor.dear', 'a+b/c=;not-split');
  assert.equal(config.services.authTokenStore.getToken('iCloud.com.levensailor.dear'), 'a+b/c=;not-split');
  config.services.authTokenStore.putToken('iCloud.com.levensailor.dear', null);
});

test('a shift-click range and a trash path stay unique', () => {
  assert.deepEqual(rangeIDs(['a', 'b', 'c', 'd'], 'b', 'd'), ['b', 'c', 'd']);
  assert.deepEqual(rangeIDs(['a', 'b', 'c'], 'c', 'a'), ['a', 'b', 'c']);
  assert.deepEqual(rangeIDs(['a'], 'missing', 'a'), ['a']);
  const notes = [
    noteFromFields('a', 'Personal/Field Notes.md', '# A', 1, false),
    noteFromFields('b', 'Projects/Field Notes.md', '# B', 1, false),
  ];
  assert.equal(trashPath(notes, notes[0]), '_Trash/Field Notes.md');
  const moved = [...notes.slice(1), noteFromFields('a', '_Trash/Field Notes.md', '# A', 1, false)];
  assert.equal(trashPath(moved, notes[1]), '_Trash/Field Notes 2.md');
});

test('iCloud session store round-trips tokens the cookie writer would mangle', () => {
  const jar = new Map<string, string>();
  const store = cloudSessionStore({
    getItem: key => jar.get(key) ?? null,
    setItem: (key, value) => { jar.set(key, value); },
    removeItem: key => { jar.delete(key); },
  });
  store.putToken('iCloud.com.levensailor.dear', 'a+b/c=;not-split');
  assert.equal(store.getToken('iCloud.com.levensailor.dear'), 'a+b/c=;not-split');
  assert.equal(jar.get('dear.cksession.iCloud.com.levensailor.dear'), 'a+b/c=;not-split');
  store.putToken('iCloud.com.levensailor.dear', null);
  assert.equal(store.getToken('iCloud.com.levensailor.dear'), null);
});

test('an opening Apple window is not a finished sign-in', () => {
  assert.equal(signInAttemptFinished({ ckErrorCode: 'UNKNOWN_ERROR' }), false);
  assert.equal(signInAttemptFinished({ ckErrorCode: 'SIGN_IN_FAILED' }), true);
  assert.equal(cloudSessionFromMessage({ ckSession: 'token' }), 'token');
  assert.equal(cloudSessionFromMessage({ ready: true }), undefined);
});

test('note text is fetched from the Notes zone', async () => {
  let requested: unknown;
  const notes = await fetchNoteBodies({ async fetchRecords(ids, options) {
    requested = { ids, options };
    return { records: [record('A', 'Inbox/A.md')] };
  } }, ['A'], signal());
  assert.deepEqual(requested, { ids: ['A'], options: { zoneID: { zoneName: 'Notes' } } });
  assert.equal(notes[0]?.folder, 'Inbox');
  assert.equal(notes[0]?.partial, undefined);
});

test('account change discards an in-flight response', async () => {
  const session = new AbortController();
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    session.abort();
    return { zones: [{ records: [record('PRIVATE')], syncToken: 'new' }] };
  } }, emptySnapshot(), session.signal), { name: 'AbortError' });
});
