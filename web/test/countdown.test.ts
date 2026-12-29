import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { countdownBody, countdownDays, countdownFields, countdownLabel, countdownRoots, isCountdownFolder, isCountdownRoot, sortCountdowns } from '../src/countdown.ts';

const fixture = JSON.parse(readFileSync(new URL('../../shared/countdown-fixtures.json', import.meta.url), 'utf8')) as {
  today: string;
  body: string;
  fields: { name: string; date: string; icon: string };
  labels: { date: string; days: number; label: string }[];
  sort: { name: string; date: string }[];
  sorted: string[];
  upcoming: string[];
};

test('countdown notes, labels, and sort match the shared fixture', () => {
  assert.deepEqual(countdownFields(fixture.fields.name, fixture.body), fixture.fields);
  assert.equal(countdownBody(fixture.fields), fixture.body);
  for (const row of fixture.labels) {
    assert.equal(countdownDays(row.date, fixture.today), row.days, row.date);
    assert.equal(countdownLabel(row.days), row.label, row.date);
  }
  assert.deepEqual(sortCountdowns(fixture.sort, fixture.today).map(item => item.name), fixture.sorted);
  assert.deepEqual(sortCountdowns(fixture.sort.filter(item => countdownDays(item.date, fixture.today) >= 0), fixture.today).map(item => item.name), fixture.upcoming);
  assert.equal(isCountdownRoot('Countdown'), true);
  assert.equal(isCountdownRoot('Countdown 2'), true);
  assert.equal(isCountdownRoot('Countdown Old'), false);
  assert.deepEqual(countdownRoots(['Countdown/Trip', 'Inbox']), ['Countdown']);
  assert.equal(isCountdownFolder('Countdown', ['Countdown']), true);
  assert.equal(isCountdownFolder('Countdown', []), false);
});
