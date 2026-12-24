import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { bookmarkSnapshot, syncDigest } from '../src/bookmarks.ts';
import {
  composeRaindrop, limiterWait, newLimiter, parseRaindrop, raindropAPI, raindropNodes, raindropNoteID, RaindropClient, readRaindrop,
  retryDelay, statsSignature, withStamp, type Fetcher, type RaindropFields,
} from '../src/raindrop.ts';
import { freshState, syncRaindrop, type SyncHost, type SyncNote, type SyncState } from '../src/raindropSync.ts';
import { encodeRaindropTokenPayload, parseRaindropTokenPayload, raindropToken, saveRaindropToken, syncRaindropToken } from '../src/raindropToken.ts';

const fixtures = JSON.parse(readFileSync(new URL('../../shared/raindrop-fixtures.json', import.meta.url), 'utf8')) as {
  digests: { text: string; digest: string }[];
  bodies: { fields: RaindropFields; stamp?: { id: string; base: string; folder: string; deleted?: boolean }; body: string }[];
  stats: { body: unknown; signature: string }[];
  retries: { status: number; headers: Record<string, string>; attempt: number; now: number; delay: number | null }[];
  noteIDs: { remote: string; id: string }[];
};

const headers = (values: Record<string, string> = {}) => ({ get: (name: string) => Object.entries(values).find(([key]) => key.toLowerCase() === name.toLowerCase())?.[1] ?? null });

test('the merge digest, note bodies, stats, retries, and note ids match the shared fixtures', async () => {
  for (const item of fixtures.digests) assert.equal(syncDigest(item.text), item.digest, item.text);
  for (const item of fixtures.bodies) {
    assert.equal(composeRaindrop(item.fields, item.stamp), item.body);
    const parsed = parseRaindrop(item.body);
    assert.deepEqual(parsed.fields, item.fields);
    assert.deepEqual(parsed.stamp, item.stamp);
  }
  for (const item of fixtures.stats) assert.equal(statsSignature(item.body), item.signature);
  for (const item of fixtures.retries) assert.equal(retryDelay(item.status, headers(item.headers), item.attempt, item.now) ?? null, item.delay, JSON.stringify(item));
  for (const item of fixtures.noteIDs) assert.equal(await raindropNoteID(item.remote), item.id);
});

test('Chrome keeps the readable merge base, and Raindrop fields go into a digest', () => {
  assert.equal(bookmarkSnapshot('A', 'https://a', 'F'), 'A\0https://a\0F');
  assert.match(bookmarkSnapshot('A', 'https://a', 'F', 'x'), /^r1-[0-9a-f]{16}$/);
  assert.notEqual(bookmarkSnapshot('A', 'https://a', 'F', 'x'), bookmarkSnapshot('A', 'https://a', 'F', 'y'));
});

test('a raindrop reads from the API shape and its note body round-trips', () => {
  const drop = readRaindrop({ _id: 7, collection: { $id: 3 }, title: 'Dear', link: 'https://dearnotes.app', excerpt: 'Notes\n\nyou fawn over', note: 'Mine', tags: ['b', 'a', 'a'], highlights: [{ _id: 'h', text: 'Line', note: 'why', color: 'yellow' }] });
  assert.ok(drop);
  assert.equal(drop.collection, 3);
  const body = composeRaindrop({ title: drop.title, url: drop.link, tags: drop.tags, excerpt: drop.excerpt, note: drop.note, highlights: drop.highlights }, { id: '7', base: 'r1-x', folder: 'Work' });
  assert.equal(body, '---\ntags: [a, b]\n---\n\n# Dear\n\nhttps://dearnotes.app\n\n> Notes\n>\n> you fawn over\n\nMine\n\n## Highlights\n\n- Line — why\n\n<!-- dear-raindrop {"id":"7","base":"r1-x","folder":"Work"} -->\n');
  const parsed = parseRaindrop(body);
  assert.deepEqual(parsed.fields, { title: 'Dear', url: 'https://dearnotes.app', tags: ['a', 'b'], excerpt: 'Notes\n\nyou fawn over', note: 'Mine', highlights: [{ text: 'Line', note: 'why' }] });
  assert.deepEqual(parsed.stamp, { id: '7', base: 'r1-x', folder: 'Work' });
  assert.equal(withStamp(body, undefined).includes('dear-raindrop'), false);
  assert.equal(readRaindrop({ title: 'no id' }), undefined);
});

test('collections map to folders, Unsorted maps to the top folder, and Trash is left out', () => {
  const nodes = raindropNodes(
    [{ id: 1, title: 'Work' }, { id: 2, title: 'Read/Later', parent: 1 }, { id: 3, title: 'Shared', level: 2 }],
    [
      { id: 10, collection: 2, title: 'Deep', link: 'https://a', excerpt: '', note: '', tags: [], highlights: [] },
      { id: 11, collection: -1, title: 'Loose', link: 'https://b', excerpt: '', note: '', tags: [], highlights: [] },
      { id: 12, collection: -99, title: 'Gone', link: 'https://c', excerpt: '', note: '', tags: [], highlights: [] },
    ],
  );
  assert.deepEqual(nodes.map(node => [node.id, node.parentId, node.title, node.unmodifiable ?? false]), [
    ['c1', '0', 'Work', false], ['c2', 'c1', 'Read-Later', false], ['c3', '0', 'Shared', true], ['10', 'c2', 'Deep', false], ['11', '0', 'Loose', false],
  ]);
});

test('a 429 waits for the reset the server gives, then the request succeeds', async () => {
  const sleeps: number[] = [];
  let calls = 0;
  const fetch: Fetcher = async () => {
    calls++;
    if (calls < 3) return { status: 429, ok: false, headers: headers({ 'X-RateLimit-Limit': '120', 'X-RateLimit-Remaining': '0', 'X-RateLimit-Reset': '1798000003' }), json: async () => ({}) };
    return { status: 200, ok: true, headers: headers({ 'X-RateLimit-Remaining': '119', 'X-RateLimit-Reset': '1798000060' }), json: async () => ({ result: true, user: { _id: 1, fullName: 'Jeff' } }) };
  };
  const client = new RaindropClient('secret', { fetch, sleep: async ms => { sleeps.push(ms); }, now: () => 1_798_000_000_000, limiter: newLimiter() });
  assert.equal(await client.user(), 'Jeff');
  assert.equal(calls, 3);
  assert.ok(sleeps.length >= 2);
  assert.ok(sleeps.every(ms => ms >= 3000 && ms <= 3500), JSON.stringify(sleeps));
});

test('repeated 429s stop after five retries with a clear error, and a rejected token is not retried', async () => {
  const limited: Fetcher = async () => ({ status: 429, ok: false, headers: headers(), json: async () => ({}) });
  const slept: number[] = [];
  const client = new RaindropClient('secret', { fetch: limited, sleep: async ms => { slept.push(ms); }, now: () => 0, limiter: newLimiter() });
  await assert.rejects(client.stats(), /limiting requests/);
  assert.deepEqual(slept.filter(ms => ms !== 0), [1000, 2000, 4000, 8000, 16000]);
  let calls = 0;
  const rejected = new RaindropClient('bad', { fetch: async () => { calls++; return { status: 401, ok: false, headers: headers(), json: async () => ({}) }; }, sleep: async () => {}, limiter: newLimiter() });
  await assert.rejects(rejected.user(), /rejected the token/);
  assert.equal(calls, 1);
});

test('the client waits when the server says the minute is spent and keeps under its own budget', () => {
  const limiter = newLimiter();
  limiter.remaining = 1;
  limiter.reset = 5000;
  assert.equal(limiterWait(limiter, 1000), 4250);
  const busy = { sent: Array.from({ length: 100 }, (_, i) => i * 10) };
  assert.equal(limiterWait(busy, 1000), 59_000);
});

test('requests carry the Bearer token and JSON body the API expects', async () => {
  const seen: { url: string; method: string; headers: Record<string, string>; body?: string }[] = [];
  const fetch: Fetcher = async (url, init) => { seen.push({ url, ...init }); return { status: 200, ok: true, headers: headers(), json: async () => ({ result: true, item: { _id: 5 } }) }; };
  const client = new RaindropClient('tok', { fetch, sleep: async () => {}, limiter: newLimiter() });
  await client.create({ title: 'T', url: 'https://t', tags: ['x'], excerpt: '', note: '', highlights: [] }, 3);
  assert.equal(seen[0].url, `${raindropAPI}/raindrop`);
  assert.equal(seen[0].method, 'POST');
  assert.equal(seen[0].headers.Authorization, 'Bearer tok');
  assert.equal(seen[0].headers['Content-Type'], 'application/json');
  assert.deepEqual(JSON.parse(seen[0].body!), { link: 'https://t', title: 'T', excerpt: '', note: '', tags: ['x'], collection: { $id: 3 } });
});

// A small Raindrop server with the documented routes and reply shapes.
type Drop = { _id: number; collection: { $id: number }; title: string; link: string; excerpt: string; note: string; tags: string[]; highlights: { text: string; note: string }[] };
class FakeRaindrop {
  collections: { _id: number; title: string; parent?: { $id: number }; access: { level: number } }[] = [];
  drops: Drop[] = [];
  changed = '2026-12-01T00:00:00.000Z';
  next = 1000;
  log: string[] = [];
  permanentDeletes = 0;
  fetch: Fetcher = async (url, init) => {
    const path = url.slice(raindropAPI.length);
    this.log.push(`${init.method} ${path.split('?')[0]}`);
    const body = init.body ? JSON.parse(init.body) as Record<string, unknown> : {};
    const ok = (value: unknown) => ({ status: 200, ok: true, headers: headers({ 'X-RateLimit-Remaining': '100', 'X-RateLimit-Reset': '0' }), json: async () => value });
    const notFound = () => ({ status: 404, ok: false, headers: headers(), json: async () => ({ result: false }) });
    const touch = () => { this.changed = new Date(Date.parse(this.changed) + 1000).toISOString(); };
    let match: RegExpExecArray | null;
    if (path === '/user/stats') {
      const live = this.drops.filter(drop => drop.collection.$id !== -99);
      return ok({ result: true, items: [{ _id: 0, count: live.length }, { _id: -1, count: live.filter(drop => drop.collection.$id === -1).length }, { _id: -99, count: this.drops.length - live.length }], meta: { changedBookmarksDate: this.changed, pro: false } });
    }
    if (path === '/collections') return ok({ result: true, items: this.collections.filter(item => !item.parent) });
    if (path === '/collections/childrens') return ok({ result: true, items: this.collections.filter(item => item.parent) });
    if ((match = /^\/raindrops\/(-?\d+)\?perpage=(\d+)&page=(\d+)&sort=created$/.exec(path))) {
      const [collection, perpage, page] = [Number(match[1]), Number(match[2]), Number(match[3])];
      const items = this.drops.filter(drop => collection === 0 ? drop.collection.$id !== -99 : drop.collection.$id === collection).sort((a, b) => a._id - b._id);
      return ok({ result: true, items: items.slice(page * perpage, page * perpage + perpage), count: items.length });
    }
    if ((match = /^\/raindrop\/(\d+)$/.exec(path))) {
      const drop = this.drops.find(item => item._id === Number(match![1]));
      if (init.method === 'GET') return drop ? ok({ result: true, item: drop }) : notFound();
      if (!drop) return notFound();
      if (init.method === 'PUT') { Object.assign(drop, body); touch(); return ok({ result: true, item: drop }); }
      if (init.method === 'DELETE') {
        if (drop.collection.$id === -99) { this.permanentDeletes++; this.drops = this.drops.filter(item => item !== drop); }
        else drop.collection = { $id: -99 };
        touch();
        return ok({ result: true });
      }
    }
    if (path === '/raindrop' && init.method === 'POST') {
      const drop: Drop = { _id: this.next++, collection: (body.collection as { $id: number }) ?? { $id: -1 }, title: String(body.title ?? ''), link: String(body.link), excerpt: String(body.excerpt ?? ''), note: String(body.note ?? ''), tags: (body.tags as string[]) ?? [], highlights: [] };
      this.drops.push(drop);
      touch();
      return ok({ result: true, item: drop });
    }
    if (path === '/import/url/exists') return ok({ result: true, ids: this.drops.filter(drop => (body.urls as string[]).includes(drop.link)).map(drop => drop._id) });
    if (path === '/collection' && init.method === 'POST') {
      const item = { _id: this.next++, title: String(body.title), ...(body.parent ? { parent: body.parent as { $id: number } } : {}), access: { level: 4 } };
      this.collections.push(item);
      return ok({ result: true, item });
    }
    if ((match = /^\/collection\/(\d+)$/.exec(path))) {
      const item = this.collections.find(entry => entry._id === Number(match![1]));
      if (!item) return notFound();
      if (init.method === 'PUT') { Object.assign(item, body); return ok({ result: true, item }); }
      if (init.method === 'DELETE') {
        this.collections = this.collections.filter(entry => entry !== item);
        for (const drop of this.drops) if (drop.collection.$id === item._id) drop.collection = { $id: -99 };
        touch();
        return ok({ result: true });
      }
    }
    throw new Error(`unexpected ${init.method} ${path}`);
  };
  drop(id: number, collection: number, title: string, link: string, extra: Partial<Drop> = {}) {
    this.drops.push({ _id: id, collection: { $id: collection }, title, link, excerpt: '', note: '', tags: [], highlights: [], ...extra });
  }
}

class Library implements SyncHost {
  notes_ = new Map<string, SyncNote>();
  clock = 1_000_000;
  editing = new Set<string>();
  notes() { return [...this.notes_.values()].filter(note => note.path.startsWith('Raindrop/') || note.body.includes('<!-- dear-raindrop ')).map(note => ({ ...note, editing: this.editing.has(note.id) })); }
  async save(id: string, path: string, body: string) { this.notes_.set(id, { id, path, body, modified: this.clock, trashed: path.startsWith('_Trash/'), editing: false }); }
  async trash(id: string) { const note = this.notes_.get(id)!; await this.save(id, this.uniquePath('_Trash', note.path.split('/').pop()!.replace(/\.md$/, '')), note.body); }
  uniquePath(folder: string, base: string) { let path = `${folder}/${base}.md`; for (let n = 2; [...this.notes_.values()].some(note => note.path.toLowerCase() === path.toLowerCase()); n++) path = `${folder}/${base} ${n}.md`; return path; }
  now() { return this.clock; }
  byPath(path: string) { return [...this.notes_.values()].find(note => note.path === path); }
  paths() { return [...this.notes_.values()].map(note => note.path).sort(); }
  edit(path: string, change: (body: string) => string) { const note = this.byPath(path)!; this.clock += 10_000; this.notes_.set(note.id, { ...note, body: change(note.body), modified: this.clock }); }
}

async function run(server: FakeRaindrop, library: Library, state: SyncState, extra: Partial<Parameters<typeof syncRaindrop>[0]> = {}) {
  const client = new RaindropClient('tok', { fetch: server.fetch, sleep: async () => {}, now: () => library.clock, limiter: newLimiter() });
  library.clock += 61_000;
  return syncRaindrop({ client, host: library, root: 'Raindrop', state, ...extra });
}

test('a first sync builds the folder tree, and a quiet poll only reads the stats', async () => {
  const server = new FakeRaindrop();
  server.collections.push({ _id: 1, title: 'Work', access: { level: 4 } }, { _id: 2, title: 'Reading', parent: { $id: 1 }, access: { level: 4 } });
  server.drop(10, 2, 'Deep work', 'https://deep.example', { tags: ['focus'], excerpt: 'A book', highlights: [{ text: 'Quote', note: '' }] });
  server.drop(11, -1, 'Loose', 'https://loose.example');
  const library = new Library();
  const first = await run(server, library, freshState());
  assert.equal(first.scanned, true);
  assert.deepEqual(library.paths(), ['Raindrop/Loose.md', 'Raindrop/Work/Reading/Deep work.md', 'Raindrop/Work/Reading/_folder.md', 'Raindrop/Work/_folder.md']);
  const deep = parseRaindrop(library.byPath('Raindrop/Work/Reading/Deep work.md')!.body);
  assert.deepEqual(deep.fields.tags, ['focus']);
  assert.equal(deep.fields.excerpt, 'A book');
  assert.deepEqual(deep.fields.highlights, [{ text: 'Quote', note: '' }]);
  assert.equal(deep.stamp?.id, '10');
  assert.equal(library.byPath('Raindrop/Loose.md')!.id, await raindropNoteID('11'));
  server.log = [];
  const quiet = await run(server, library, first.state);
  assert.equal(quiet.scanned, false);
  assert.deepEqual(server.log, ['GET /user/stats']);
});

test('more than one page of raindrops is read in full', async () => {
  const server = new FakeRaindrop();
  for (let id = 1; id <= 120; id++) server.drop(id, -1, `Item ${id}`, `https://example.com/${id}`);
  const library = new Library();
  await run(server, library, freshState());
  assert.equal(library.paths().length, 120);
  assert.equal(server.log.filter(line => line === 'GET /raindrops/0').length, 3);
});

test('a remote edit shows on the next poll, and a Dear edit goes to Raindrop', async () => {
  const server = new FakeRaindrop();
  server.drop(10, -1, 'Old', 'https://a.example');
  const library = new Library();
  let state = (await run(server, library, freshState())).state;
  server.drops[0].title = 'New';
  server.drops[0].note = 'From Raindrop';
  server.changed = '2026-12-02T00:00:00.000Z';
  state = (await run(server, library, state)).state;
  const note = [...library.notes_.values()][0];
  assert.equal(parseRaindrop(note.body).fields.title, 'New');
  assert.equal(parseRaindrop(note.body).fields.note, 'From Raindrop');
  library.edit(note.path, body => body.replace('From Raindrop', 'From Dear').replace('# New', '---\ntags: [later]\n---\n\n# New'));
  state = (await run(server, library, state)).state;
  assert.equal(server.drops[0].note, 'From Dear');
  assert.deepEqual(server.drops[0].tags, ['later']);
  server.log = [];
  const settled = await run(server, library, state);
  assert.equal(settled.scanned, false, 'the push left nothing to do');
});

test('a new note in a Raindrop folder becomes a raindrop in that collection', async () => {
  const server = new FakeRaindrop();
  server.collections.push({ _id: 1, title: 'Work', access: { level: 4 } });
  const library = new Library();
  const state = (await run(server, library, freshState())).state;
  await library.save('NEW', 'Raindrop/Work/Site.md', '# Site\n\nhttps://site.example\n\nWhy I saved it\n');
  await run(server, library, state);
  const created = server.drops.find(drop => drop.link === 'https://site.example');
  assert.ok(created);
  assert.equal(created.collection.$id, 1);
  assert.equal(created.note, 'Why I saved it');
  assert.equal(parseRaindrop(library.notes_.get('NEW')!.body).stamp?.id, String(created._id));
});

test('trashing a note moves the raindrop to Raindrop Trash and never deletes from Trash', async () => {
  const server = new FakeRaindrop();
  server.drop(10, -1, 'A', 'https://a.example');
  const library = new Library();
  let state = (await run(server, library, freshState())).state;
  const note = [...library.notes_.values()][0];
  await library.trash(note.id);
  state = (await run(server, library, state)).state;
  assert.equal(server.drops[0].collection.$id, -99);
  assert.equal(parseRaindrop(library.notes_.get(note.id)!.body).stamp?.deleted, true);
  await run(server, library, state, { force: true });
  await run(server, library, state, { force: true });
  assert.equal(server.permanentDeletes, 0);
  assert.equal(server.log.filter(line => line === 'DELETE /raindrop/10').length, 1);
});

test('a raindrop deleted in Raindrop is found in Trash and the note goes to the Dear Trash', async () => {
  const server = new FakeRaindrop();
  server.drop(10, -1, 'A', 'https://a.example');
  server.drop(11, -1, 'B', 'https://b.example');
  const library = new Library();
  let state = (await run(server, library, freshState())).state;
  server.drops[0].collection = { $id: -99 };
  server.changed = '2026-12-03T00:00:00.000Z';
  state = (await run(server, library, state)).state;
  assert.ok(server.log.includes('GET /raindrops/-99'));
  const moved = library.notes_.get(await raindropNoteID('10'))!;
  assert.equal(moved.trashed, true);
  assert.equal(parseRaindrop(moved.body).stamp?.deleted, true);
  assert.equal(library.notes_.get(await raindropNoteID('11'))!.trashed, false);
  server.drops[0].collection = { $id: -1 };
  server.changed = '2026-12-04T00:00:00.000Z';
  await run(server, library, state);
  assert.equal(library.notes_.get(await raindropNoteID('10'))!.trashed, false, 'restoring it in Raindrop brings the note back');
});

test('more than three Dear deletes wait for a yes, and a sync that would trash most notes is blocked', async () => {
  const server = new FakeRaindrop();
  for (let id = 1; id <= 6; id++) server.drop(id, -1, `N${id}`, `https://n${id}.example`);
  const library = new Library();
  let state = (await run(server, library, freshState())).state;
  const ids = [...library.notes_.keys()];
  for (const id of ids.slice(0, 4)) await library.trash(id);
  const held = await run(server, library, state);
  assert.equal(held.pending.length, 4);
  assert.equal(server.drops.filter(drop => drop.collection.$id === -99).length, 0);
  const confirmed = await run(server, library, held.state, { confirmed: new Set(held.pending.map(item => item.noteId)) });
  assert.equal(server.drops.filter(drop => drop.collection.$id === -99).length, 4);
  state = confirmed.state;

  const other = new FakeRaindrop();
  for (let id = 1; id <= 6; id++) other.drop(id, -1, `N${id}`, `https://n${id}.example`);
  const mirror = new Library();
  const start = (await run(other, mirror, freshState())).state;
  for (const drop of other.drops.slice(0, 5)) drop.collection = { $id: -99 };
  other.changed = '2026-12-05T00:00:00.000Z';
  const blocked = await run(other, mirror, start);
  assert.match(blocked.warning ?? '', /^Raindrop listed fewer bookmarks/);
  assert.equal([...mirror.notes_.values()].filter(note => note.trashed).length, 0);
});

test('a note being edited is left alone until it is closed', async () => {
  const server = new FakeRaindrop();
  server.drop(10, -1, 'A', 'https://a.example');
  const library = new Library();
  const state = (await run(server, library, freshState())).state;
  const id = [...library.notes_.keys()][0];
  library.editing.add(id);
  server.drops[0].title = 'Changed';
  server.changed = '2026-12-06T00:00:00.000Z';
  await run(server, library, state);
  assert.equal(parseRaindrop(library.notes_.get(id)!.body).fields.title, 'A');
});

test('two devices that sync the same raindrop make one note', async () => {
  const server = new FakeRaindrop();
  server.drop(10, -1, 'A', 'https://a.example');
  const library = new Library();
  await run(server, library, freshState());
  await run(server, library, freshState());
  assert.equal(library.paths().length, 1);
});

test('the token record round-trips and an older app rewriting the host tokens record does not touch it', async () => {
  assert.deepEqual(parseRaindropTokenPayload(encodeRaindropTokenPayload({ token: 'abc-123', modified: 42 })), { token: 'abc-123', modified: 42 });
  assert.throws(() => parseRaindropTokenPayload('{"token":"has space","modified":1}'));
  assert.equal(parseRaindropTokenPayload('{"token":"","modified":0}'), undefined);
  const records = new Map<string, { recordName: string; recordType: string; recordChangeTag: string; fields: { payload: { value: string } } }>();
  let tag = 0;
  const database = {
    fetchRecords: async (id: string) => { const record = records.get(id); return record ? { records: [record] } : { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] }; },
    saveRecords: async (record: { recordName: string; recordType: string; fields: { payload: { value: string } } }) => { const saved = { ...record, recordChangeTag: String(++tag) }; records.set(record.recordName, saved); return { records: [saved] }; },
  };
  const mac = new Map<string, string>();
  const jarFor = (map: Map<string, string>) => ({ getItem: (key: string) => map.get(key) ?? null, setItem: (key: string, value: string) => { map.set(key, value); } });
  saveRaindropToken('test-token-1', 5000, jarFor(mac));
  await syncRaindropToken(database as never, 6000, jarFor(mac));
  assert.equal(records.get('Dear-Raindrop-Token-v1')?.recordType, 'DearAppearance');
  await database.saveRecords({ recordName: 'Dear-Host-Tokens-v1', recordType: 'DearAppearance', fields: { payload: { value: '{"github":{"token":"ghp_x","modified":7000}}' } } });
  const web = new Map<string, string>();
  await syncRaindropToken(database as never, 8000, jarFor(web));
  assert.equal(raindropToken(jarFor(web)), 'test-token-1');
  saveRaindropToken('', 9000, jarFor(web));
  await syncRaindropToken(database as never, 9500, jarFor(web));
  await syncRaindropToken(database as never, 9600, jarFor(mac));
  assert.equal(raindropToken(jarFor(mac)), '', 'a revoke on one device reaches the other');
});
