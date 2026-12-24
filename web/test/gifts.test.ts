import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { frontMatterProperties, noteTitle, splitFrontMatter } from '../src/frontMatter.ts';
import {
  addedTime, cleanAvailability, cleanCheckedAt, cleanCurrency, cleanDate, cleanImage, cleanLine, cleanMoney, cleanName, cleanNotes, cleanPriority, cleanQuantity,
  cleanStatus, cleanTax, cleanURL, configBody, duplicateList, emptyGift, filterGifts, freshConfig, giftBody, giftLimits, giftStatuses, giftsConfigID, giftsRoots,
  isConfigNote, isGiftsFolder, isWrapped, linkFromPaste, listNames, listTotals, migrateConfig, nextListName, readConfig, readGift, sortGifts, stateCounts,
  stateLabel, stateOf, statusFor, titleFromURL, withListDetails, withoutList, withTax, withWrapped,
  type GiftFields, type GiftList, type GiftSort, type GiftState, type GiftStatus, type GiftsConfig,
} from '../src/gifts.ts';
import { namedNoteID } from '../src/kanban/model.ts';
import { pastedGift, type UnfurlResult } from '../src/unfurl.ts';

type TotalsRow = { name: string; budget: number | null; spent: number; planned: number; gifts: number };
type Fixtures = {
  clean: Record<'money' | 'tax' | 'currency' | 'status' | 'name' | 'line' | 'url' | 'notes' | 'priority' | 'date', [string, string][]> & {
    tax_math: [number, string, number][]; quantity: [string, number][];
  };
  states: { of: [GiftStatus, GiftState][]; status_for: [GiftStatus, GiftState, GiftStatus][]; wrapped: [GiftStatus, boolean, GiftStatus][]; labels: [GiftState, string][] };
  bodies: { name: string; fields: GiftFields; body: string; read: GiftFields; title: string }[];
  wish: { name: string; fields: GiftFields; body: string; keys: string[]; hostile: string };
  hostile: { name: string; body: string; read: GiftFields }[];
  config: { body: string; read: GiftsConfig; written: string; title: string };
  lists_config: { name: string; body: string; read: GiftsConfig; written: string; fresh: string };
  migrations: { name: string; lists: GiftList[]; gifts: Partial<GiftFields>[]; expected: string[]; spent?: number }[];
  duplicates: { name: string; from: string; to: string; lists: GiftList[] }[];
  next_list: [string, string][];
  totals: {
    config: GiftsConfig; list: string; gifts: GiftFields[];
    recipients: TotalsRow[]; budget: number; spent: number; planned: number; otherCurrency: number; lists: string[];
  };
  list_totals: { name: string; config: GiftsConfig; list: string; gifts: Partial<GiftFields>[]; recipients: TotalsRow[]; budget: number; spent: number; planned: number };
  sorting: {
    items: { fields: Partial<GiftFields>; modified: number }[];
    orders: [GiftSort, string[]][];
    filters: { state: GiftState | 'all'; showPurchased: boolean; person?: string; titles: string[] }[];
    counts: Record<GiftState, number>;
  };
  paste: {
    links: [string, string][];
    titles: [string, string][];
    added: { name: string; url: string; list: string; currency: string; now: string; result: UnfurlResult; fields: Partial<GiftFields> }[];
  };
  product: {
    availability: [string, string][]; checked_at: [string, string][]; image: [string, string][];
    fields: GiftFields; body: string; keys: string[]; hostile: string;
  };
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/gifts-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const blank = emptyGift('');
const full = (fields: Partial<GiftFields>): GiftFields => ({ ...blank, ...fields });

test('every field goes through the same cleaner the Mac and iPhone use', () => {
  const { clean } = fixtures;
  for (const [input, output] of clean.money) assert.equal(cleanMoney(input), output, `money ${input}`);
  for (const [input, output] of clean.tax) assert.equal(cleanTax(input), output, `tax ${input}`);
  for (const [input, output] of clean.currency) assert.equal(cleanCurrency(input), output, `currency ${input}`);
  for (const [input, output] of clean.status) assert.equal(cleanStatus(input), output, `status ${input}`);
  for (const [input, output] of clean.name) assert.equal(cleanName(input), output, `name ${JSON.stringify(input)}`);
  for (const [input, output] of clean.line) assert.equal(cleanLine(input, giftLimits.title), output, `line ${JSON.stringify(input)}`);
  for (const [input, output] of clean.url) assert.equal(cleanURL(input), output, `url ${input}`);
  for (const [input, output] of clean.notes) assert.equal(cleanNotes(input), output, `notes ${JSON.stringify(input)}`);
  for (const [input, output] of clean.priority) assert.equal(cleanPriority(input), output, `priority ${input}`);
  for (const [input, output] of clean.quantity) assert.equal(cleanQuantity(input), output, `quantity ${input}`);
  for (const [input, output] of clean.date) assert.equal(cleanDate(input), output, `date ${input}`);
  for (const [amount, tax, output] of clean.tax_math) assert.equal(withTax(amount, tax), output, `tax ${amount} at ${tax}`);
  assert.equal(cleanLine('a'.repeat(250), giftLimits.title).length, 200);
  assert.equal(cleanLine('b'.repeat(150), giftLimits.store).length, 100);
});

test('the six stored statuses map to Wanted, Purchased, and Received / Given, and keep their stored value', () => {
  const { states } = fixtures;
  for (const [status, state] of states.of) assert.equal(stateOf(status), state, status);
  for (const [current, state, status] of states.status_for) assert.equal(statusFor(state, current), status, `${current} to ${state}`);
  for (const [status, wrapped, next] of states.wrapped) assert.equal(withWrapped(status, wrapped), next, `${status} wrapped ${wrapped}`);
  for (const [state, label] of states.labels) assert.equal(stateLabel(state), label, state);
  assert.ok(isWrapped('wrapped'));
  assert.ok(!isWrapped('to_wrap'));
});

test('an item note is front matter only, and injected line breaks or fences never add a key', () => {
  for (const fixture of fixtures.bodies) {
    const body = giftBody(fixture.fields);
    assert.equal(body, fixture.body, fixture.name);
    assert.deepEqual(readGift(body), full(fixture.read), fixture.name);
    assert.equal(noteTitle(body), fixture.title, fixture.name);
    const keys = frontMatterProperties(splitFrontMatter(body).head).map(property => property.key);
    assert.deepEqual(keys, ['title', 'recipient', 'occasion', 'status', 'store', 'url', 'price', 'currency', 'hidden_where', 'notes'], fixture.name);
    assert.equal(splitFrontMatter(body).rest, '', fixture.name);
  }
  for (const fixture of fixtures.hostile) assert.deepEqual(readGift(fixture.body), full(fixture.read), fixture.name);
});

test('priority, quantity, and date added round-trip, and older clients still read the keys they know', () => {
  const { wish } = fixtures;
  const body = giftBody(wish.fields);
  assert.equal(body, wish.body, wish.name);
  assert.deepEqual(readGift(body), full(wish.fields));
  assert.deepEqual(frontMatterProperties(splitFrontMatter(body).head).map(property => property.key), wish.keys);
  assert.ok(giftStatuses.some(item => item.status === readGift(body).status), 'the status key keeps a value older clients know');
  const hostile = readGift(wish.hostile);
  assert.deepEqual([hostile.priority, hostile.quantity, hostile.added], ['nice', 1, '']);
});

test('product fields from a pasted link are cleaned, and written only once set', () => {
  const { product } = fixtures;
  for (const [input, output] of product.availability) assert.equal(cleanAvailability(input), output, `availability ${input}`);
  for (const [input, output] of product.checked_at) assert.equal(cleanCheckedAt(input), output, `checked ${input}`);
  for (const [input, output] of product.image) assert.equal(cleanImage(input), output, `image ${input}`);
  assert.equal(cleanImage(`data:image/jpeg;base64,${'A'.repeat(giftLimits.image)}`), '');
  const body = giftBody(product.fields);
  assert.equal(body, product.body);
  assert.deepEqual(readGift(body), full(product.fields));
  assert.deepEqual(frontMatterProperties(splitFrontMatter(body).head).map(property => property.key), product.keys);
  const hostile = readGift(product.hostile);
  assert.deepEqual([hostile.availability, hostile.checkedAt, hostile.image], ['', '', '']);
});

test('the config round-trips lists, people, budgets, tax, and currency', () => {
  const { config } = fixtures;
  assert.deepEqual(readConfig(config.body), config.read);
  assert.equal(configBody(readConfig(config.body)), config.written);
  assert.deepEqual(readConfig(config.written), config.read);
  assert.equal(noteTitle(config.written), config.title);
  assert.ok(isConfigNote({ path: 'Gifts/_gifts.md', body: '' }));
  assert.ok(isConfigNote({ path: 'Gifts/Other.md', body: config.written }));
  assert.ok(!isConfigNote({ path: 'Gifts/Scarf.md', body: giftBody(fixtures.bodies[0].fields) }));
});

test('a list keeps an optional date and budget, and a new board starts with My wish list and no holiday', () => {
  const lists = fixtures.lists_config;
  assert.deepEqual(readConfig(lists.body), lists.read, lists.name);
  assert.equal(configBody(readConfig(lists.body)), lists.written);
  assert.deepEqual(readConfig(lists.written), { ...lists.read, lists: lists.read.lists.map(item => ({ ...item })) });
  assert.equal(configBody(freshConfig()), lists.fresh);
  assert.doesNotMatch(lists.fresh, /holiday|christmas/i);
  for (const line of lists.written.split('\n')) if (/^(date|budget):/.test(line)) assert.doesNotMatch(line, /^[-*]/);
});

test('Holiday data from earlier versions migrates to lists with every item, price, and status', () => {
  for (const fixture of fixtures.migrations) {
    const config: GiftsConfig = { currency: 'USD', tax: '', lists: fixture.lists };
    const gifts = fixture.gifts.map(full);
    const migrated = migrateConfig(config, gifts);
    assert.deepEqual(listNames(migrated, gifts), fixture.expected, fixture.name);
    if (fixture.spent !== undefined) assert.equal(listTotals(migrated, fixture.expected[0], gifts).spent, fixture.spent, fixture.name);
    for (const gift of gifts) {
      const kept = readGift(giftBody(gift));
      assert.deepEqual([kept.occasion, kept.price, kept.status], [gift.occasion, gift.price, gift.status], fixture.name);
    }
  }
});

test('duplicating a list copies people and budgets but never items', () => {
  const base = readConfig(fixtures.config.body);
  for (const copy of fixtures.duplicates) assert.deepEqual(duplicateList(base, copy.from, copy.to).lists, copy.lists, copy.name);
  for (const [name, next] of fixtures.next_list) assert.equal(nextListName(name), next, name);
  const gifts = fixtures.totals.gifts.map(gift => ({ ...gift, occasion: 'Holiday 2025', recipient: gift.recipient === 'Kim' ? 'Mom' : gift.recipient }));
  const copied = duplicateList(base, 'Holiday 2025', 'Holiday 2026');
  const fresh = listTotals(copied, 'Holiday 2026', gifts);
  assert.deepEqual(fresh.recipients.map(row => [row.name, row.budget, row.gifts, row.spent]), [['Mom', 15000, 0, 0], ['Sam', null, 0, 0]]);
  assert.equal(gifts.filter(gift => gift.occasion === 'Holiday 2026').length, 0);
});

test('renaming or removing a list changes only that list', () => {
  const base = readConfig(fixtures.lists_config.body);
  const renamed = withListDetails(base, 'birthday – sam', { name: 'Sam turns 9', date: '2027-03-15', budget: '$80' });
  assert.deepEqual(renamed.lists.map(item => [item.name, item.date, item.budget, item.recipients.length]), [['My wish list', '', '', 0], ['Sam turns 9', '2027-03-15', '80.00', 1], ['Bad', '', '', 0]]);
  assert.deepEqual(withoutList(base, 'BAD').lists.map(item => item.name), ['My wish list', 'Birthday – Sam']);
  assert.deepEqual(withListDetails(base, 'Unlisted', { name: 'Later', date: '', budget: '' }).lists.at(-1), { name: 'Later', date: '', budget: '', recipients: [] });
});

test('budget against spent per person and in total, with tax and quantity', () => {
  const { totals } = fixtures;
  const result = listTotals(totals.config, totals.list, totals.gifts);
  assert.deepEqual(result.recipients, totals.recipients);
  assert.equal(result.budget, totals.budget);
  assert.equal(result.spent, totals.spent);
  assert.equal(result.planned, totals.planned);
  assert.equal(result.otherCurrency, totals.otherCurrency);
  assert.deepEqual(listNames(totals.config, totals.gifts), totals.lists);
  const own = fixtures.list_totals;
  const mine = listTotals(own.config, own.list, own.gifts.map(full));
  assert.deepEqual(mine.recipients, own.recipients, own.name);
  assert.deepEqual([mine.budget, mine.spent, mine.planned], [own.budget, own.spent, own.planned], own.name);
});

test('items sort by date added, priority, price, and status, and filter by status and person', () => {
  const { sorting } = fixtures;
  const items = sorting.items.map(item => { const fields = full(item.fields); return { fields, since: addedTime(fields, item.modified) }; });
  for (const [sort, titles] of sorting.orders) assert.deepEqual(sortGifts(items, sort).map(item => item.fields.title), titles, sort);
  for (const filter of sorting.filters) {
    assert.deepEqual(filterGifts(items, filter).map(item => item.fields.title), filter.titles, JSON.stringify(filter));
  }
  assert.deepEqual(stateCounts(items), sorting.counts);
});

test('a pasted link becomes a filled-in item, even from a store that does not share details', () => {
  const { paste } = fixtures;
  for (const [text, url] of paste.links) assert.equal(linkFromPaste(text), url, text);
  for (const [url, title] of paste.titles) assert.equal(titleFromURL(url), title, url);
  for (const fixture of paste.added) {
    const fields = pastedGift(fixture.url, fixture.list, fixture.currency, fixture.result, new Date(fixture.now));
    assert.deepEqual(fields, full(fixture.fields), fixture.name);
    assert.deepEqual(readGift(giftBody(fields)), full(fixture.fields), fixture.name);
  }
});

test('Gifts folders and the config id match the native app', async () => {
  assert.deepEqual(giftsRoots(['Gifts', 'Gifts/2026', 'Gifts 2', 'Gift ideas', 'House']), ['Gifts', 'Gifts 2']);
  assert.ok(isGiftsFolder('Gifts', ['Gifts']));
  assert.ok(isGiftsFolder('Gifts/Archive', ['Gifts']));
  assert.ok(!isGiftsFolder('Gifts', []));
  assert.ok(!isGiftsFolder('Gift ideas', ['Gift ideas']));
  assert.equal(await giftsConfigID('Gifts/Archive'), await namedNoteID('gifts', 'Gifts'));
});
