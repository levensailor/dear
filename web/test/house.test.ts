import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { folderName } from '../src/library.ts';
import { addInterval, daysBetween, houseBadge, houseBody, houseChores, houseEvery, houseEveryChoices, houseEveryRange, houseFields, houseFileBase, houseLabel, houseRoots, houseStatus, houseUnits, isHouseFolder, todayISO } from '../src/house.ts';

test('starter chores are the household list, each on a schedule the tile wheels can show', () => {
  assert.deepEqual(houseChores.map(chore => chore.name), [
    'Car oil change',
    'Taxes',
    'Car registration',
    'Trim hedges',
    'Test smoke alarms',
    'Replace batteries in key fobs',
    'Replace air filter',
    'Replace water filter in fridge',
    'Dust miniblinds',
    'Clean under furniture',
    'Wipe down couch',
    'Collect limbs and pinecones in backyard',
    'Clean bathtub and shower',
    'Clean rugs',
    'Organize pantry',
    'Check tire pressure',
    'Clean gutters',
    'Organize Tools',
    'Check subscriptions and cancel unused',
    'Touch up paint',
    'Wipe down light switches',
    'Sweep the porch and stairs',
  ]);
  for (const chore of houseChores) {
    assert.ok(chore.every >= houseEveryRange.min && chore.every <= houseEveryRange.max, chore.name);
    assert.ok(houseUnits.some(item => item.unit === chore.unit), chore.name);
  }
  const find = (name: string) => houseChores.find(chore => chore.name === name);
  assert.deepEqual(find('Replace air filter'), { room: 'Heating and cooling', name: 'Replace air filter', every: 3, unit: 'month' });
  assert.deepEqual(find('Replace water filter in fridge'), { room: 'Kitchen', name: 'Replace water filter in fridge', every: 6, unit: 'month' });
  assert.equal(find('Test smoke alarms')?.unit, 'month');
  assert.equal(find('Check tire pressure')?.unit, 'month');
  assert.equal(find('Taxes')?.unit, 'year');
  assert.match(readFileSync(new URL('../../project.yml', import.meta.url), 'utf8'), /house-chores\.json/);
  assert.match(readFileSync(new URL('../../Dear/Integrations/House.swift', import.meta.url), 'utf8'), /house-chores/);
});

test('the corner badge counts down in days, then weeks, months, and years', () => {
  assert.equal(houseBadge(0), 'Today');
  assert.equal(houseBadge(5), '5d');
  assert.equal(houseBadge(13), '13d');
  assert.equal(houseBadge(21), '3w');
  assert.equal(houseBadge(181), '6mo');
  assert.equal(houseBadge(800), '2y');
  assert.equal(houseBadge(-4), '4d late');
});

test('the number wheel offers 1 to 10 and keeps an older, larger interval', () => {
  assert.deepEqual(houseEveryChoices(3), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  assert.deepEqual(houseEveryChoices(12), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12]);
  assert.deepEqual(houseUnits.map(item => item.label), ['Days', 'Weeks', 'Months', 'Years']);
});

test('a month interval lands on the same calendar day, and February clamps', () => {
  assert.equal(addInterval('2026-12-13', 3, 'month'), '2027-03-13');
  assert.equal(addInterval('2026-12-13', 6, 'month'), '2027-06-13');
  assert.equal(addInterval('2026-12-13', 1, 'week'), '2026-12-20');
  assert.equal(addInterval('2026-01-31', 1, 'month'), '2026-02-28');
  assert.equal(addInterval('2024-02-29', 1, 'year'), '2025-02-28');
  assert.equal(addInterval('2026-12-13', -3, 'month'), '2026-09-13');
});

test('the countdown says months for filters and days for a weekly chore', () => {
  const today = '2026-12-13';
  const airLeft = daysBetween(today, addInterval(today, 3, 'month'));
  const waterLeft = daysBetween(today, addInterval(today, 6, 'month'));
  assert.equal(houseLabel(airLeft, 'month'), '3 months left');
  assert.equal(houseLabel(waterLeft, 'month'), '6 months left');
  assert.equal(houseLabel(0, 'month'), 'Due today');
  assert.equal(houseLabel(30, 'month'), '1 month left');
  assert.equal(houseLabel(30, 'week'), '4 weeks left');
  assert.equal(houseLabel(7, 'week'), '7 days left');
  assert.equal(houseLabel(1, 'day'), '1 day left');
  assert.equal(houseLabel(-3, 'day'), '3 days overdue');
  assert.equal(houseLabel(-90, 'month'), '3 months overdue');
  assert.equal(houseEvery(3, 'month'), 'Every 3 months');
  assert.equal(houseEvery(1, 'week'), 'Every week');
  const fields = { name: 'Replace or clean the air filter', room: 'Kitchen', every: 3, unit: 'month' as const, done: '2026-09-13' };
  assert.deepEqual(houseStatus(fields, today), { days: 0, label: 'Due today', tone: 'due' });
  assert.equal(houseStatus({ ...fields, done: today }, today).label, '3 months left');
});

test('a chore note round-trips and a House folder is reserved', () => {
  const body = houseBody({ name: 'Replace the refrigerator water filter', room: 'Kitchen', every: 6, unit: 'month', done: '2026-12-13' });
  assert.deepEqual(houseFields('Replace the refrigerator water filter', body), {
    name: 'Replace the refrigerator water filter', room: 'Kitchen', every: 6, unit: 'month', done: '2026-12-13',
  });
  assert.equal(houseFields('Untitled', 'hello'), undefined);
  assert.equal(houseFileBase('Clean out the fridge; toss expired food and wipe shelves').includes('/'), false);
  assert.equal(folderName('House'), undefined);
  assert.equal(folderName('House 2'), undefined);
  assert.equal(isHouseFolder('House', ['House']), true);
  assert.equal(isHouseFolder('House', []), false);
  assert.deepEqual(houseRoots(['House/Filter.md', 'Notes', 'House 2/Mop.md']), ['House', 'House 2']);
  assert.equal(todayISO(new Date(2026, 11, 13)), '2026-12-13');
});
