import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { accountBody, billHistoryText, enteredBill } from '../src/library.ts';
import { overlayPlaidHistory, parseSnapshot, withPlaidMonths } from '../src/plaid.ts';
import { applyStatements, statementsFromBody } from '../src/cloudSchema.ts';

const fixtures = JSON.parse(readFileSync(new URL('../../shared/plaid-snapshot-fixtures.json', import.meta.url), 'utf8')) as {
  snapshot: unknown;
  overlay: { gmail: string; plaid: { period: string; amount: string }[]; merged: string };
};

test('the shared Plaid snapshot parses into accounts, upcoming, and months', () => {
  const snapshot = parseSnapshot(fixtures.snapshot);
  assert.equal(snapshot.items[0]?.institution, 'First Platypus Bank');
  assert.equal(snapshot.accounts[0]?.current, '120.50');
  assert.equal(snapshot.upcoming[0]?.predicted_next_date, '2027-01-02');
  assert.equal(snapshot.subscriptions[0]?.merchant, 'Netflix');
  assert.equal(snapshot.months[0]?.months[0]?.amount, '40.00');
  assert.equal(snapshot.reconnect, false);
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

test('a Plaid statement replaces a saved Gmail month', () => {
  const body = accountBody({ name: 'Power', provider: 'Duke', account: '', signin: '', autopay: false, bill: '10.00' }, '2026-12:97.30');
  const next = applyStatements(body, [{ id: 'ACCOUNT:2026-12', accountId: 'ACCOUNT', period: '2026-12', amount: 40, source: 'plaid' }]);
  assert.match(next, /2026-12:40\.00/);
  assert.equal(enteredBill(next), '10.00');
});
