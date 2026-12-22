import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { billResets, billSchedule, billStatus, parseBillSchedule, withBillSchedule, type BillSchedule } from '../src/bills.ts';
import { accountBody, applyBillHistory, parseBillHistory } from '../src/library.ts';

type Fixtures = {
  schedules: { paid: string | null; every: string | null; unit: string | null; schedule: BillSchedule | null }[];
  status: { paid: string; every: number; unit: BillSchedule['unit']; today: string; days: number }[];
  resets: { paid: string | null; before: string; after: string; resets: boolean }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/bill-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const fields = { name: 'Power', provider: 'Duke', account: '', signin: '', autopay: false, bill: '' };

test('an account reads its paid date and interval the same as the Mac and iPhone', () => {
  for (const row of fixtures.schedules) {
    assert.deepEqual(parseBillSchedule(row.paid ?? undefined, row.every ?? undefined, row.unit ?? undefined) ?? null, row.schedule, JSON.stringify(row));
  }
});

test('the countdown runs from the paid date by the interval', () => {
  for (const row of fixtures.status) {
    assert.equal(billStatus({ paid: row.paid, every: row.every, unit: row.unit }, row.today).days, row.days, JSON.stringify(row));
  }
  assert.equal(billStatus({ paid: '2026-11-05', every: 1, unit: 'month' }, '2026-12-10').tone, 'overdue');
});

test('a newer Gmail statement counts as paid', () => {
  for (const row of fixtures.resets) {
    const schedule = row.paid ? { paid: row.paid, every: 1, unit: 'month' as const } : undefined;
    assert.equal(billResets(schedule, row.before, row.after), row.resets, JSON.stringify(row));
  }
});

test('the schedule is saved on the account and survives an edit and a statement', () => {
  const schedule: BillSchedule = { paid: '2026-11-05', every: 1, unit: 'month' };
  const body = accountBody(fields, '2026-11:91.75', schedule);
  assert.match(body, /\npaid: "2026-11-05"\nevery: 1\nunit: month\n---/);
  assert.deepEqual(billSchedule(body), schedule);
  const changed = withBillSchedule(body, { ...schedule, every: 2, unit: 'week' });
  assert.deepEqual(billSchedule(changed), { paid: '2026-11-05', every: 2, unit: 'week' });
  assert.equal(changed.split('\n').filter(line => line.startsWith('every:')).length, 1);

  const next = applyBillHistory(body, parseBillHistory('2026-11:91.75,2026-12:97.30'), '2026-12-22');
  assert.ok(next);
  assert.deepEqual(billSchedule(next), { paid: '2026-12-22', every: 1, unit: 'month' });
  const same = applyBillHistory(accountBody(fields, '2026-11:91.75'), parseBillHistory('2026-11:91.75,2026-12:97.30'), '2026-12-22');
  assert.equal(billSchedule(same ?? ''), undefined);
});
