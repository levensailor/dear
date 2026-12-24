import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { frontMatterProperties, noteTitle, splitFrontMatter } from '../src/frontMatter.ts';
import {
  cleanAvailability, cleanCheckedAt, cleanCurrency, cleanImage, cleanLine, cleanMoney, cleanName, cleanNotes, cleanStatus, cleanTax, cleanURL, configBody, copyOccasion, giftBody, giftLimits,
  giftsConfigID, giftsRoots, isConfigNote, isGiftsFolder, nextOccasionName, occasionNames, occasionTotals, readConfig, readGift, withTax,
  type GiftFields, type GiftOccasion, type GiftsConfig,
} from '../src/gifts.ts';
import { namedNoteID } from '../src/kanban/model.ts';

type Fixtures = {
  clean: Record<'money' | 'tax' | 'currency' | 'status' | 'name' | 'line' | 'url' | 'notes', [string, string][]> & { tax_math: [number, string, number][] };
  bodies: { name: string; fields: GiftFields; body: string; read: GiftFields; title: string }[];
  hostile: { name: string; body: string; read: GiftFields }[];
  config: { body: string; read: GiftsConfig; written: string; title: string };
  copies: { name: string; from: string; to: string; occasions: GiftOccasion[] }[];
  next_occasion: [string, number, string][];
  totals: {
    config: GiftsConfig; occasion: string; gifts: GiftFields[];
    recipients: { name: string; budget: number | null; spent: number; planned: number; gifts: number }[];
    budget: number; spent: number; planned: number; otherCurrency: number; occasions: string[];
  };
  product: {
    availability: [string, string][]; checked_at: [string, string][]; image: [string, string][];
    fields: GiftFields; body: string; keys: string[]; hostile: string;
  };
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/gifts-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const noProduct = { availability: '', checkedAt: '', image: '' };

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
  for (const [amount, tax, output] of clean.tax_math) assert.equal(withTax(amount, tax), output, `tax ${amount} at ${tax}`);
  assert.equal(cleanLine('a'.repeat(250), giftLimits.title).length, 200);
  assert.equal(cleanLine('b'.repeat(150), giftLimits.store).length, 100);
});

test('a gift note is front matter only, and injected line breaks or fences never add a key', () => {
  for (const fixture of fixtures.bodies) {
    const body = giftBody(fixture.fields);
    assert.equal(body, fixture.body, fixture.name);
    assert.deepEqual(readGift(body), { ...noProduct, ...fixture.read }, fixture.name);
    assert.equal(noteTitle(body), fixture.title, fixture.name);
    const keys = frontMatterProperties(splitFrontMatter(body).head).map(property => property.key);
    assert.deepEqual(keys, ['title', 'recipient', 'occasion', 'status', 'store', 'url', 'price', 'currency', 'hidden_where', 'notes'], fixture.name);
    assert.equal(splitFrontMatter(body).rest, '', fixture.name);
  }
  for (const fixture of fixtures.hostile) assert.deepEqual(readGift(fixture.body), { ...noProduct, ...fixture.read }, fixture.name);
});

test('product fields from a pasted link are cleaned, and written only once set', () => {
  const { product } = fixtures;
  for (const [input, output] of product.availability) assert.equal(cleanAvailability(input), output, `availability ${input}`);
  for (const [input, output] of product.checked_at) assert.equal(cleanCheckedAt(input), output, `checked ${input}`);
  for (const [input, output] of product.image) assert.equal(cleanImage(input), output, `image ${input}`);
  assert.equal(cleanImage(`data:image/jpeg;base64,${'A'.repeat(giftLimits.image)}`), '');
  const body = giftBody(product.fields);
  assert.equal(body, product.body);
  assert.deepEqual(readGift(body), product.fields);
  assert.deepEqual(frontMatterProperties(splitFrontMatter(body).head).map(property => property.key), product.keys);
  const hostile = readGift(product.hostile);
  assert.deepEqual([hostile.availability, hostile.checkedAt, hostile.image], ['', '', '']);
});

test('the config round-trips occasions, recipients, budgets, tax, and currency', () => {
  const { config } = fixtures;
  assert.deepEqual(readConfig(config.body), config.read);
  assert.equal(configBody(readConfig(config.body)), config.written);
  assert.deepEqual(readConfig(config.written), config.read);
  assert.equal(noteTitle(config.written), config.title);
  assert.ok(isConfigNote({ path: 'Gifts/_gifts.md', body: '' }));
  assert.ok(isConfigNote({ path: 'Gifts/Other.md', body: config.written }));
  assert.ok(!isConfigNote({ path: 'Gifts/Scarf.md', body: giftBody(fixtures.bodies[0].fields) }));
});

test('copying an occasion copies recipients and budgets but never gifts', () => {
  const base = readConfig(fixtures.config.body);
  for (const copy of fixtures.copies) assert.deepEqual(copyOccasion(base, copy.from, copy.to).occasions, copy.occasions, copy.name);
  for (const [name, year, next] of fixtures.next_occasion) assert.equal(nextOccasionName(name, year), next, name);
  const gifts = fixtures.totals.gifts.map(gift => ({ ...gift, occasion: 'Holiday 2025', recipient: gift.recipient === 'Kim' ? 'Mom' : gift.recipient }));
  const copied = copyOccasion(base, 'Holiday 2025', 'Holiday 2026');
  const fresh = occasionTotals(copied, 'Holiday 2026', gifts);
  assert.deepEqual(fresh.recipients.map(row => [row.name, row.budget, row.gifts, row.spent]), [['Mom', 15000, 0, 0], ['Sam', null, 0, 0]]);
  assert.equal(gifts.filter(gift => gift.occasion === 'Holiday 2026').length, 0);
});

test('budget against spent per recipient and in total, with tax', () => {
  const { totals } = fixtures;
  const result = occasionTotals(totals.config, totals.occasion, totals.gifts);
  assert.deepEqual(result.recipients, totals.recipients);
  assert.equal(result.budget, totals.budget);
  assert.equal(result.spent, totals.spent);
  assert.equal(result.planned, totals.planned);
  assert.equal(result.otherCurrency, totals.otherCurrency);
  assert.deepEqual(occasionNames(totals.config, totals.gifts), totals.occasions);
});

test('Gifts folders and the config id match the native app', async () => {
  assert.deepEqual(giftsRoots(['Gifts', 'Gifts/2026', 'Gifts 2', 'Gift ideas', 'House']), ['Gifts', 'Gifts 2']);
  assert.ok(isGiftsFolder('Gifts', ['Gifts']));
  assert.ok(isGiftsFolder('Gifts/Archive', ['Gifts']));
  assert.ok(!isGiftsFolder('Gifts', []));
  assert.ok(!isGiftsFolder('Gift ideas', ['Gift ideas']));
  assert.equal(await giftsConfigID('Gifts/Archive'), await namedNoteID('gifts', 'Gifts'));
});
