import assert from 'node:assert/strict';
import { test } from 'node:test';
import { accountBody, applyBillHistory, chartValues, lastPayment, parseBillHistory, paymentMonth, paymentSeries, sparklinePaths } from '../src/library.ts';
import { syncLabel } from '../src/statements.ts';

test('bill history round-trips onto the note and the line breaks at a missing month', () => {
  const body = accountBody({ name: 'Power', provider: 'Duke Energy', account: '123456', signin: 'https://example.com', autopay: true, bill: '1.00' });
  const next = applyBillHistory(body, [
    { period: '2026-01', amount: '10.00' },
    { period: '2026-02', amount: '20.00' },
    { period: '2026-04', amount: '30.00' },
  ]);
  assert.ok(next);
  assert.match(next, /bill_history: "2026-01:10\.00,2026-02:20\.00,2026-04:30\.00"/);
  assert.match(next, /bill: "1\.00"/);
  assert.match(next, /provider: "Duke Energy"/);
  assert.equal(applyBillHistory(next, parseBillHistory('2026-01:10.00,2026-02:20.00,2026-04:30.00')), undefined);
  const gapped = sparklinePaths(chartValues(parseBillHistory('2026-01:10.00,2026-02:20.00,2026-04:30.00')));
  const continuous = sparklinePaths(chartValues(parseBillHistory('2026-01:10.00,2026-02:20.00')));
  assert.equal(gapped.length, 2);
  assert.equal(continuous.length, 1);
});

test('a manual Gmail search says what happened', () => {
  assert.equal(syncLabel(undefined), 'Add the bridge address and read token first.');
  assert.equal(syncLabel({ searched: false, matched: 0, skipped: 0 }), 'Connect Gmail in Settings.');
  assert.equal(syncLabel({ searched: true, matched: 0, skipped: 2 }), 'No new statement.');
  assert.equal(syncLabel({ searched: true, matched: 1, skipped: 0 }), 'Saved 1 statement.');
  assert.equal(syncLabel({ searched: true, matched: 2, skipped: 0 }), 'Saved 2 statements.');
});

test('the last payment is the newest Gmail month, labeled by month and year', () => {
  const body = accountBody({ name: 'Power', provider: 'Duke', account: '', signin: '', autopay: false, bill: '142.18' }, '2026-11:91.75,2026-12:97.30');
  assert.deepEqual(lastPayment(body), { period: '2026-12', amount: '97.30' });
  assert.equal(paymentMonth('2026-12'), 'Dec 2026');
  assert.equal(paymentMonth('2027-01'), 'Jan 2027');
  assert.equal(lastPayment(accountBody({ name: 'Gym', provider: '', account: '', signin: '', autopay: false, bill: '40.00' }, '')), undefined);
});

test('the history chart runs month by month and leaves a gap for a missing month', () => {
  const series = paymentSeries(parseBillHistory('2026-09:104.00,2026-11:91.75,2026-12:97.30'));
  assert.deepEqual(series, [
    { period: '2026-09', amount: 104 },
    { period: '2026-10', amount: null },
    { period: '2026-11', amount: 91.75 },
    { period: '2026-12', amount: 97.3 },
  ]);
  assert.equal(paymentSeries(parseBillHistory('2023-01:1.00,2026-12:2.00')).length, 36);
  assert.deepEqual(paymentSeries([]), []);
});
