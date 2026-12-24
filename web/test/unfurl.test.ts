import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { ticketNote } from '../src/describe.ts';
import { emptyGift } from '../src/gifts.ts';
import {
  applyProduct, checkedStamp, hostOf, isManualOnlyHost, pastedGift, pasteNotice, readUnfurl, refreshCooldown, refreshWait, storeFromURL, stripTracking,
  unfurlPath, unfurlProduct, unfurlTicketNote, type UnfurlResult,
} from '../src/unfurl.ts';

type Fixtures = { strip: [string, string][]; manual_hosts: [string, boolean][]; store: [string, string][] };
const fixtures = JSON.parse(readFileSync(new URL('../../shared/unfurl-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const thumb = 'data:image/jpeg;base64,/9j/4AAQSkZJRg==';

type Saved = { recordType: string; recordName: string; fields: Record<string, { value: string | number }> };

function database(fail = false) {
  const saved: Saved[] = [];
  return {
    saved,
    saveRecords: async (record: Saved) => {
      saved.push(record);
      return fail ? { hasErrors: true } : { records: [{ recordName: record.recordName }] };
    },
  };
}

function server(status: number, body: unknown) {
  const calls: { url: string; init: RequestInit }[] = [];
  const fetcher = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
  }) as unknown as typeof fetch;
  return { calls, fetcher };
}

test('tracking parameters, store names, and manual-entry stores match the proxy and the Mac and iPhone', () => {
  for (const [input, output] of fixtures.strip) assert.equal(stripTracking(input), output, input);
  for (const [host, manual] of fixtures.manual_hosts) assert.equal(isManualOnlyHost(host), manual, host);
  for (const [url, store] of fixtures.store) assert.equal(storeFromURL(url), store, url);
  assert.equal(hostOf('https://[2001:db8::1]:443/x'), '2001:db8::1');
});

test('a product link is looked up with a gifts ticket and only its cleaned address', async () => {
  const db = database();
  const product = { title: 'Blue Mug', image: thumb, price: '24.00', currency: 'CAD', availability: 'in_stock', store: 'Mug Shop' };
  const { calls, fetcher } = server(200, { state: 'ready', url: 'https://shop.test/products/blue-mug', product });
  const result = await unfurlProduct(db, 'https://shop.test/products/blue-mug?utm_source=x&fbclid=y#top', fetcher);
  assert.deepEqual(result, { state: 'ready', url: 'https://shop.test/products/blue-mug', product });
  assert.equal(db.saved.length, 1);
  assert.equal(db.saved[0].recordType, 'DearShare');
  assert.equal(db.saved[0].fields.note.value, unfurlTicketNote);
  assert.notEqual(unfurlTicketNote, ticketNote);
  assert.equal(calls[0].url, unfurlPath);
  assert.deepEqual(JSON.parse(String(calls[0].init.body)), { ticket: db.saved[0].recordName, url: 'https://shop.test/products/blue-mug' });
  assert.equal(calls[0].init.referrerPolicy, 'no-referrer');
});

test('Amazon and Target open manual entry without reaching the server', async () => {
  for (const url of ['https://www.amazon.com/dp/B000123/ref=sr_1_1?tag=x-20', 'https://www.target.com/p/thing/-/A-1?ref=y']) {
    const db = database();
    const { calls, fetcher } = server(200, {});
    const result = await unfurlProduct(db, url, fetcher);
    assert.equal(result.state, 'manual', url);
    assert.equal(db.saved.length + calls.length, 0, url);
  }
  const result = await unfurlProduct(database(), 'https://www.amazon.com/dp/B000123/ref=sr_1_1?tag=x-20&th=1', server(200, {}).fetcher);
  assert.deepEqual(result, { state: 'manual', url: 'https://www.amazon.com/dp/B000123?th=1', store: 'amazon.com' });
});

test('a pasted Amazon link is named from its slug when it has one and says why it was not read', async () => {
  const now = new Date('2026-12-24T15:00:00Z');
  for (const [url, title] of [
    ['https://www.amazon.com/Nelko-Bluetooth-Label-Printer/dp/B0C3L93F2Q?th=1', 'Nelko Bluetooth Label Printer'],
    ['https://www.amazon.com/dp/B0C3L93F2Q?th=1', 'Item from amazon.com'],
  ]) {
    const result = await unfurlProduct(database(), url, server(200, {}).fetcher);
    const item = pastedGift(url, 'My wish list', 'USD', result, now);
    assert.equal(item.title, title, url);
    assert.equal(item.store, 'amazon.com', url);
    assert.equal(item.image ?? '', '', url);
    assert.match(pasteNotice(item, 'My wish list', result), /The web app can't read amazon\.com pages, so use Add photo/, url);
  }
  const shop = pastedGift('https://shop.test/p', 'My wish list', 'USD', { state: 'manual', url: 'https://shop.test/p', store: 'shop.test' }, now);
  assert.equal(pasteNotice(shop, 'My wish list', { state: 'manual', url: shop.url, store: 'shop.test' }),
    "Added Item from shop.test to My wish list. shop.test doesn't share details, so open the item to add its price.");
});

test('every failure is manual entry, never an error', async () => {
  const url = 'https://shop.test/products/blue-mug';
  const manual = { state: 'manual', url, store: 'shop.test' };
  assert.deepEqual(await unfurlProduct(database(true), url, server(200, {}).fetcher), manual);
  assert.deepEqual(await unfurlProduct(null, url, server(200, {}).fetcher), manual);
  for (const [status, body] of [[422, { state: 'rejected' }], [503, { state: 'unavailable' }], [200, { state: 'ready', product: { title: '' } }], [200, 'nonsense'], [200, { state: 'ready', product: null }]] as const) {
    assert.equal((await unfurlProduct(database(), url, server(status, body).fetcher)).state, 'manual', JSON.stringify(body));
  }
  const thrown = (async () => { throw new TypeError('offline'); }) as unknown as typeof fetch;
  assert.deepEqual(await unfurlProduct(database(), url, thrown), manual);
  assert.deepEqual(await unfurlProduct(database(), 'javascript:alert(1)', server(200, {}).fetcher), { state: 'manual', url: '', store: '' });
});

test('answers are cleaned field by field', () => {
  const read = readUnfurl({
    state: 'ready', url: 'https://shop.test/p?utm_campaign=z',
    product: { title: 'Mug\nstatus: given', image: 'https://cdn.test/track.gif', price: '$1,024.5', currency: 'xyz', availability: 'gone', store: 'Shop\u0007' },
  }, 'https://shop.test/p');
  assert.deepEqual(read, { state: 'ready', url: 'https://shop.test/p', product: { title: 'Mug status: given', image: '', price: '1024.50', currency: '', availability: '', store: 'Shop' } });
});

test('a lookup fills the form but keeps what was typed, and a manual store keeps the address and domain', () => {
  const now = new Date('2026-12-23T18:04:05.123Z');
  const ready: UnfurlResult = { state: 'ready', url: 'https://shop.test/p', product: { title: 'Blue Mug', image: thumb, price: '24.00', currency: 'CAD', availability: 'in_stock', store: 'Mug Shop' } };
  const filled = applyProduct({ ...emptyGift('Holiday 2026', 'Mom'), url: 'https://shop.test/p?utm_source=x' }, ready, now);
  assert.deepEqual(filled, {
    ...emptyGift('Holiday 2026', 'Mom'),
    url: 'https://shop.test/p', title: 'Blue Mug', store: 'Mug Shop', price: '24.00', currency: 'CAD', availability: 'in_stock', image: thumb, checkedAt: '2026-12-23T18:04:05Z',
  });
  const typed = applyProduct({ ...emptyGift('Holiday 2026'), title: 'Mug for Mom', store: 'Corner shop' }, ready, now);
  assert.deepEqual([typed.title, typed.store, typed.price], ['Mug for Mom', 'Corner shop', '24.00']);
  const manual = applyProduct(emptyGift('Holiday 2026'), { state: 'manual', url: 'https://www.amazon.com/dp/B1', store: 'amazon.com' }, now);
  assert.deepEqual([manual.url, manual.store, manual.title, manual.checkedAt], ['https://www.amazon.com/dp/B1', 'amazon.com', '', '']);
  assert.equal(checkedStamp(now), '2026-12-23T18:04:05Z');
});

test('refresh waits out the cooldown and never re-reads Amazon or Target', () => {
  const checked = Date.parse('2026-12-23T18:00:00Z');
  const gift = { ...emptyGift('Holiday 2026'), url: 'https://shop.test/p', checkedAt: '2026-12-23T18:00:00Z' };
  assert.equal(refreshWait(gift, checked + 60_000), refreshCooldown - 60_000);
  assert.equal(refreshWait(gift, checked + refreshCooldown), 0);
  assert.equal(refreshWait({ ...gift, checkedAt: '' }, checked), 0);
  assert.equal(refreshWait({ ...gift, url: 'https://www.amazon.com/dp/B1' }, checked + refreshCooldown), Number.POSITIVE_INFINITY);
  assert.equal(refreshWait({ ...gift, url: '' }, checked), Number.POSITIVE_INFINITY);
});
