import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { emptyGift, giftBody, readGift, type GiftFields } from '../src/gifts.ts';
import {
  escapeCsvFormula, exportGiftsCsv, giftCsvColumns, parseCsv, planCsvImport, suggestCsvMapping,
  type CsvMapping,
} from '../src/giftsCsv.ts';

type CsvFixtures = {
  columns: string[];
  formula_escape: [string, string][];
  export_cases: {
    name: string;
    gifts: GiftFields[];
    list_filter: string;
    filtered_csv: string;
    all_csv: string;
  }[];
  mapping_cases: {
    name: string;
    headers: string[];
    expected: CsvMapping;
  }[];
  import_cases: {
    name: string;
    csv: string;
    target_list: string;
    default_currency: string;
    ready: GiftFields[];
    skipped_lines: number[];
  }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/gifts-csv-fixtures.json', import.meta.url), 'utf8')) as CsvFixtures;
const blank = emptyGift('');

test('CSV export escapes formula-like cells, quotes, commas, and embedded newlines', () => {
  assert.deepEqual([...giftCsvColumns], fixtures.columns);
  for (const [input, expected] of fixtures.formula_escape) {
    assert.equal(escapeCsvFormula(input), expected, `formula ${JSON.stringify(input)}`);
  }
  for (const item of fixtures.export_cases) {
    assert.equal(exportGiftsCsv(item.gifts, item.list_filter), item.filtered_csv, `${item.name} (filtered)`);
    assert.equal(exportGiftsCsv(item.gifts), item.all_csv, `${item.name} (all)`);
  }
});

test('export then import round-trips recipients, items, prices, statuses, URLs, hidden_where, formulas, and newlines', () => {
  const original = fixtures.export_cases[0].gifts;
  const csv = exportGiftsCsv(original);
  const parsed = parseCsv(csv);
  assert.equal(parsed.fileError, undefined);
  const mapping = suggestCsvMapping(parsed.headers);
  const plan = planCsvImport(parsed, mapping, 'Fallback', 'USD');
  assert.equal(plan.fileError, undefined);
  assert.deepEqual(plan.skipped, []);
  assert.equal(plan.ready.length, original.length);

  // Round-trip through front-matter serialization (same escaping as build 1)
  for (let i = 0; i < original.length; i += 1) {
    const body = giftBody(plan.ready[i]);
    const roundTripped = readGift(body);
    assert.equal(roundTripped.title, plan.ready[i].title);
    assert.equal(roundTripped.recipient, original[i].recipient);
    assert.equal(roundTripped.occasion, original[i].occasion);
    assert.equal(roundTripped.status, original[i].status);
    assert.equal(roundTripped.price, original[i].price);
    assert.equal(roundTripped.currency, original[i].currency);
    assert.equal(roundTripped.store, original[i].store);
    assert.equal(roundTripped.url, original[i].url);
    assert.equal(roundTripped.notes, original[i].notes);
    assert.equal(roundTripped.priority, original[i].priority ?? 'nice');
    assert.equal(roundTripped.quantity, original[i].quantity ?? 1);
  }
  assert.equal(plan.ready[0].title, '=SUM(A1) "Deluxe", Set');
  assert.equal(plan.ready[0].hiddenWhere, '@closet top shelf');
  assert.equal(plan.ready[1].title, '+Gift Card');
  assert.equal(plan.ready[1].hiddenWhere, '-drawer');
});

test('column auto-mapping supports Dear, Google Sheets, and ThingsToGetMe headers', () => {
  for (const item of fixtures.mapping_cases) {
    assert.deepEqual(suggestCsvMapping(item.headers), item.expected, item.name);
  }
});

test('import parses Google Sheets, ThingsToGetMe, and skips malformed rows with reasons', () => {
  for (const item of fixtures.import_cases) {
    const parsed = parseCsv(item.csv);
    const mapping = suggestCsvMapping(parsed.headers);
    const plan = planCsvImport(parsed, mapping, item.target_list, item.default_currency);
    assert.deepEqual(plan.ready, item.ready.map(gift => ({ ...blank, ...gift })), item.name);
    assert.deepEqual(plan.skipped.map(row => row.line), item.skipped_lines, item.name);
  }
});

test('malformed CSV files report errors and produce no ready rows', () => {
  const empty = parseCsv('   \n  ');
  assert.ok(empty.fileError);

  const unclosed = parseCsv('recipient,title\nMom,"Unclosed quote\nline 2');
  const plan = planCsvImport(unclosed, suggestCsvMapping(unclosed.headers), 'Holiday 2026', 'USD');
  assert.equal(plan.ready.length, 0);
  assert.equal(plan.skipped.length, 1);
  assert.match(plan.skipped[0].reason, /Unterminated/i);

  const extraCols = parseCsv('recipient,title\nMom,Scarf,unexpected\n');
  const extraPlan = planCsvImport(extraCols, suggestCsvMapping(extraCols.headers), 'Holiday 2026', 'USD');
  assert.equal(extraPlan.ready.length, 0);
  assert.equal(extraPlan.skipped.length, 1);
  assert.match(extraPlan.skipped[0].reason, /extra columns/i);
});
