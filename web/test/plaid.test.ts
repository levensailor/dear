import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { accountBody, billHistoryText, enteredBill } from '../src/library.ts';
import { accountStatistic, missingStreams, overlayPlaidHistory, parseSnapshot, tileMatchesMerchant, withPlaidMonths } from '../src/plaid.ts';
import { applyStatements, statementsFromBody } from '../src/cloudSchema.ts';

const fixtures = JSON.parse(readFileSync(new URL('../../shared/plaid-snapshot-fixtures.json', import.meta.url), 'utf8')) as {
  snapshot: unknown;
  overlay: { gmail: string; plaid: { period: string; amount: string }[]; merged: string };
};

test('the shared Plaid snapshot parses into accounts, upcoming, and months', () => {
  const snapshot = parseSnapshot(fixtures.snapshot);
  assert.equal(snapshot.items[0]?.institution, 'First Platypus Bank');
  assert.equal(snapshot.accounts[0]?.current, '120.50');
  assert.equal(accountStatistic(snapshot.accounts[0]!, 'First Platypus Bank').title, 'Statement balance');
  assert.equal(accountStatistic(snapshot.accounts[0]!, 'First Platypus Bank').value, '120.50');
  assert.equal(snapshot.upcoming[0]?.predicted_next_date, '2027-01-02');
  assert.equal(snapshot.subscriptions[0]?.merchant, 'Netflix');
  assert.equal(snapshot.months[0]?.months[0]?.amount, '40.00');
  assert.equal(snapshot.reconnect, false);
});

test('a credit account shows balance against the credit limit', () => {
  const card = accountStatistic({
    item_id: 'item-a', account_id: 'acc-2', name: 'Platinum Card', mask: '0883',
    type: 'credit', subtype: 'credit card', current: '18026.89', available: '1973.11', limit: '20000.00', currency: 'USD',
  }, 'Wells Fargo');
  assert.equal(card.provider, 'Wells Fargo');
  assert.equal(card.title, 'Balance');
  assert.equal(card.value, '18026.89');
  assert.equal(card.limit, '20000.00');
  assert.equal(card.ratio, 0.9013);
});

test('a credit account without a stored limit uses available plus balance', () => {
  const card = accountStatistic({
    item_id: 'item-a', account_id: 'acc-3', name: 'Credit Card', mask: '4071',
    type: 'credit', subtype: 'credit card', current: '6088.75', available: '3911.25', limit: '', currency: 'USD',
  }, 'Chase');
  assert.equal(card.limit, '10000.00');
});

test('a Plaid month replaces the Gmail amount and leaves the typed bill', () => {
  const body = accountBody({ name: 'Power', provider: 'Duke Energy', account: '123456', signin: '', autopay: true, bill: '142.18' }, fixtures.overlay.gmail);
  const next = overlayPlaidHistory(body, fixtures.overlay.plaid, '2026-12-22');
  assert.ok(next);
  assert.equal(billHistoryText(next!), fixtures.overlay.merged);
  assert.equal(enteredBill(next!), '142.18');
  const marked = withPlaidMonths(next!, ['2026-12']);
  const rows = statementsFromBody('ACCOUNT', marked);
  assert.equal(rows.find(row => row.period === '2026-12')?.source, 'plaid');
  assert.equal(rows.find(row => row.period === '2026-11')?.source, 'gmail');
});

test('a recurring merchant matches a Gmail tile by provider or title', () => {
  assert.equal(tileMatchesMerchant('Internet', 'AT&T', 'ATT'), true);
  assert.equal(tileMatchesMerchant('Power', 'Duke Energy', 'Duke Energy'), true);
  assert.equal(tileMatchesMerchant('Gym', 'Planet Fitness', 'Netflix'), false);
});

test('unmatched recurring merchants become new tiles', () => {
  const notes = [
    { title: 'Internet', body: accountBody({ name: 'Internet', provider: 'AT&T', account: '', signin: '', autopay: true, bill: '' }) },
    { title: 'Power', body: accountBody({ name: 'Power', provider: 'Duke Energy', account: '', signin: '', autopay: true, bill: '' }) },
  ];
  const missing = missingStreams(notes, [
    { stream_id: '1', merchant: 'AT&T', amount: '43.01', frequency: 'MONTHLY', last_date: '', predicted_next_date: '', category: '' },
    { stream_id: '2', merchant: 'Netflix', amount: '15.49', frequency: 'MONTHLY', last_date: '', predicted_next_date: '', category: '' },
  ]);
  assert.deepEqual(missing.map(row => row.merchant), ['Netflix']);
});

test('a Plaid statement replaces a saved Gmail month', () => {
  const body = accountBody({ name: 'Power', provider: 'Duke', account: '', signin: '', autopay: false, bill: '10.00' }, '2026-12:97.30');
  const next = applyStatements(body, [{ id: 'ACCOUNT:2026-12', accountId: 'ACCOUNT', period: '2026-12', amount: 40, source: 'plaid' }]);
  assert.match(next, /2026-12:40\.00/);
  assert.equal(enteredBill(next), '10.00');
});
