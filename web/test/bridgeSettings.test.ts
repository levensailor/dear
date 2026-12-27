import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { afterEach, beforeEach, test } from 'node:test';
import type { PrivateDatabase } from '../src/cloud.ts';
import { accountBody, noteFromFields, parseBillHistory } from '../src/library.ts';
import { bridgeBook, bridgeSettings, connectGmail, encodeBridgeBook, mergeBridge, normalizeBridge, parseBridgeBook, pullBillHistory, saveBridge, searchGmail, subscribeBridge, syncBridge, type BridgeBook } from '../src/statements.ts';

const token = 'fixture-token-'.repeat(4);
const settings = { url: 'https://bridge.example.com', token, enabled: true };
const originalStorage = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
const originalFetch = globalThis.fetch;
let data: Map<string, string>;
let storage: Pick<Storage, 'getItem' | 'setItem'>;

beforeEach(() => {
  data = new Map();
  storage = { getItem: key => data.get(key) ?? null, setItem: (key, value) => { data.set(key, value); } };
  Object.defineProperty(globalThis, 'localStorage', { value: storage, configurable: true, writable: true });
});

afterEach(() => {
  globalThis.fetch = originalFetch;
  if (originalStorage) Object.defineProperty(globalThis, 'localStorage', originalStorage);
  else Reflect.deleteProperty(globalThis, 'localStorage');
});

test('bill bridge addresses require HTTPS and reject embedded credentials', () => {
  assert.equal(normalizeBridge('  https://bridge.example.com/  '), settings.url);
  assert.equal(normalizeBridge('https://bridge.example.com/base/'), settings.url + '/base');
  for (const value of ['', 'bridge', 'http://bridge.example.com', 'javascript:alert(1)', 'https://user:pass@bridge.example.com']) {
    assert.equal(normalizeBridge(value), '', value);
  }
});

test('bill bridge settings survive reloads and ignore damaged local data', () => {
  let changes = 0;
  const unsubscribe = subscribeBridge(() => { changes++; });
  saveBridge({ ...settings, token: ` ${token} ` }, storage, 100);
  assert.deepEqual(bridgeSettings(), settings);
  saveBridge(settings, storage, 100);
  assert.equal(changes, 1);
  unsubscribe();
  saveBridge({ ...settings, enabled: false }, storage, 200);
  assert.equal(changes, 1);
  assert.equal(bridgeSettings().enabled, false);
  data.set('dear.bill-bridge', '{broken');
  assert.deepEqual(bridgeBook(), {});
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, get() { throw new Error('Storage blocked'); } });
  assert.deepEqual(bridgeSettings(), { url: '', token: '', enabled: false });
});

test('synced bill bridge settings reject unsafe addresses, tokens, and oversized records', () => {
  const book: BridgeBook = {
    url: { value: settings.url, modified: 10 },
    token: { value: token, modified: 11 },
    enabled: { value: 'yes', modified: 12 },
  };
  assert.deepEqual(parseBridgeBook(encodeBridgeBook(book)), book);
  for (const payload of [
    'null', '[]',
    JSON.stringify({ url: { value: 'http://bridge.example.com', modified: 1 } }),
    JSON.stringify({ token: { value: 'short', modified: 1 } }),
    JSON.stringify({ token: { value: token + ' space', modified: 1 } }),
    JSON.stringify({ enabled: { value: 'maybe', modified: 1 } }),
    ' '.repeat(16001),
  ]) assert.throws(() => parseBridgeBook(payload));
  for (const length of [32, 512]) {
    const value = 'a'.repeat(length);
    assert.equal(parseBridgeBook(JSON.stringify({ token: { value, modified: 1 } })).token?.value, value);
  }
  assert.throws(() => parseBridgeBook(JSON.stringify({ token: { value: 'a'.repeat(513), modified: 1 } })));
});

test('bill bridge merges each setting separately and keeps a newer revocation', () => {
  const local: BridgeBook = {
    url: { value: settings.url, modified: 30 },
    token: { value: '', modified: 30 },
    enabled: { value: 'yes', modified: 10 },
  };
  const remote: BridgeBook = {
    token: { value: token, modified: 20 },
    enabled: { value: 'no', modified: 40 },
  };
  assert.deepEqual(mergeBridge(local, remote, 50), {
    book: {
      url: local.url,
      token: { value: '', modified: 30 },
      enabled: { value: 'no', modified: 40 },
    },
    writeLocal: true,
    writeRemote: true,
  });
});

type Saved = Parameters<PrivateDatabase['saveRecords']>[0];

function database(initial?: BridgeBook) {
  const records = new Map<string, Saved>();
  const writes: Saved[] = [];
  let version = 1;
  if (initial) records.set('Dear-Bill-Bridge-v1', {
    recordName: 'Dear-Bill-Bridge-v1', recordType: 'DearAppearance', recordChangeTag: 'initial',
    fields: { payload: { value: encodeBridgeBook(initial) } },
  });
  const state = { failRead: false };
  const db: PrivateDatabase = {
    async fetchRecordZoneChanges() { return { zones: [] }; },
    async fetchRecords(id) {
      if (state.failRead) throw { ckErrorCode: 'SERVICE_UNAVAILABLE' };
      const record = records.get(String(id));
      return { records: [record ?? { recordName: String(id), serverErrorCode: 'NOT_FOUND' }] };
    },
    async saveRecords(record) {
      const existing = records.get(record.recordName);
      if (record.recordChangeTag !== existing?.recordChangeTag) {
        return { records: [{ recordName: record.recordName, serverErrorCode: existing && !record.recordChangeTag ? 'EXISTS' : 'CONFLICT' }] };
      }
      const saved = { ...record, recordChangeTag: `v${++version}` };
      records.set(record.recordName, saved);
      writes.push({ ...record });
      return { records: [saved] };
    },
  };
  return { db, records, writes, state };
}

test('bill bridge sync creates, updates with the current tag, and recovers after a failed read', async () => {
  const cloud = database();
  saveBridge(settings, storage, 100);
  await syncBridge(cloud.db, 100);
  assert.deepEqual(cloud.writes.map(w => w.recordType), ['DearAppearance', 'BillBridge']);
  assert.equal(cloud.writes[0].recordChangeTag, undefined);

  await syncBridge(cloud.db, 110);
  assert.equal(cloud.writes.length, 2);

  saveBridge({ ...settings, token: '', enabled: false }, storage, 200);
  cloud.state.failRead = true;
  await assert.rejects(syncBridge(cloud.db, 200));
  assert.equal(cloud.writes.length, 2);
  assert.equal(bridgeSettings().token, '');

  cloud.state.failRead = false;
  await syncBridge(cloud.db, 210);
  assert.equal(cloud.writes[2].recordChangeTag, 'v2');
  const stored = parseBridgeBook(String(cloud.records.get('Dear-Bill-Bridge-v1')!.fields!.payload.value));
  assert.equal(stored.token?.value, '');
  assert.equal(stored.enabled?.value, 'no');
  const companion = cloud.records.get('Dear-Bill-Bridge-fields-v1')!;
  assert.equal(companion.fields!.token.value, '');
  assert.equal(companion.fields!.enabled.value, 0);

  data.clear();
  await syncBridge(cloud.db, 220);
  assert.deepEqual(bridgeSettings(), { url: settings.url, token: '', enabled: false });
});

function account(id: string) {
  return noteFromFields(id, `Accounts/${id}.md`, accountBody({
    name: 'Power', provider: 'Duke Energy', account: '123456', signin: '', autopay: false, bill: '50.00',
  }), 1000, false);
}

test('Gmail connection links are signed, expire after ten minutes, and omit the token', async () => {
  const before = Math.floor(Date.now() / 1000);
  const link = await connectGmail(settings);
  const after = Math.floor(Date.now() / 1000);
  assert.ok(link);
  const url = new URL(link);
  assert.equal(url.origin + url.pathname, settings.url + '/gmail/start');
  const exp = url.searchParams.get('exp')!;
  assert.ok(Number(exp) >= before + 600 && Number(exp) <= after + 600);
  assert.equal(url.searchParams.get('sig'), createHmac('sha256', token).update(exp).digest('hex'));
  assert.equal(link.includes(token), false);
  assert.equal(await connectGmail({ ...settings, token: 'short' }), undefined);
});

test('Gmail scans send authenticated account data and stop when registration fails', async () => {
  const calls: { url: string; init?: RequestInit }[] = [];
  let reject = false;
  globalThis.fetch = async (input, init) => {
    const url = String(input);
    calls.push({ url, init });
    if (url.endsWith('/v1/accounts')) return new Response('{}', { status: reject ? 401 : 200 });
    return Response.json({ searched: true, matched: 2, skipped: 1 });
  };
  const note = account('abc');
  const partial = { ...account('partial'), partial: true };
  assert.deepEqual(await searchGmail([note, partial], settings), { searched: true, matched: 2, skipped: 1 });
  assert.deepEqual(calls.map(c => c.url), [settings.url + '/v1/accounts', settings.url + '/v1/gmail/scan?now=1']);
  for (const call of calls) assert.equal(new Headers(call.init?.headers).get('Authorization'), `Bearer ${token}`);
  assert.equal(calls[0].init?.method, 'POST');
  assert.deepEqual(JSON.parse(String(calls[0].init?.body)), {
    accounts: [{ id: 'ABC', title: note.title, provider: 'Duke Energy', account_last4: '3456' }],
  });

  calls.length = 0;
  reject = true;
  assert.equal(await searchGmail([note], settings), undefined);
  assert.equal(calls.length, 1);

  calls.length = 0;
  assert.equal(await searchGmail([note], { ...settings, url: 'http://bridge.example.com' }), undefined);
  assert.equal(await searchGmail([], settings), undefined);
  assert.equal(calls.length, 0);
});

test('pulled bill history updates only matching accounts and preserves typed amounts', async () => {
  const note = account('abc');
  let failHistory = false;
  globalThis.fetch = async input => {
    if (String(input).endsWith('/v1/accounts')) return Response.json({});
    if (failHistory) return new Response('unavailable', { status: 503 });
    return Response.json({ accounts: [
      { note_id: 'unknown', months: [{ period: '2026-11', amount: '99.00' }] },
      { note_id: 'ABC', months: [{ period: '2026-11', amount: '42.10' }] },
    ] });
  };
  const updates = await pullBillHistory([note], settings);
  assert.equal(updates.length, 1);
  assert.equal(updates[0].id, 'abc');
  assert.deepEqual(parseBillHistory(updates[0].body.match(/bill_history: "([^"]*)"/)![1]), [{ period: '2026-11', amount: '42.10' }]);
  assert.match(updates[0].body, /bill: "50\.00"/);
  assert.deepEqual(await pullBillHistory([{ ...note, body: updates[0].body }], settings), []);
  failHistory = true;
  assert.deepEqual(await pullBillHistory([note], settings), []);
});
