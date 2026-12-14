import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { folderName } from '../src/library.ts';
import { addInterval, daysBetween, houseBody, houseChores, houseEvery, houseFields, houseFileBase, houseLabel, houseRoots, houseStatus, isHouseFolder, todayISO } from '../src/house.ts';

test('starter chores keep the household list and the published replacement intervals', () => {
  const names = houseChores.map(chore => chore.name);
  assert.equal(houseChores.length, 36);
  assert.ok(names.includes('Clean out the fridge; toss expired food and wipe shelves'));
  assert.ok(names.includes('Scrub the toilet, sink, tub, and shower'));
  assert.ok(names.includes('Put away seasonal clothes and shoes'));
  assert.ok(names.includes('Vacuum sofa cushions and underneath them'));
  assert.ok(names.includes('Test smoke and carbon monoxide alarms'));
  const air = houseChores.find(chore => chore.name === 'Replace or clean the air filter');
  const water = houseChores.find(chore => chore.name === 'Replace the refrigerator water filter');
  const alarms = houseChores.find(chore => chore.name === 'Test smoke and carbon monoxide alarms');
  const dryer = houseChores.find(chore => chore.name === 'Clean the dryer vent');
  const heater = houseChores.find(chore => chore.name === 'Flush the water heater');
  assert.deepEqual(air, { room: 'Forgotten corners and household upkeep', name: 'Replace or clean the air filter', every: 3, unit: 'month' });
  assert.deepEqual(water, { room: 'Kitchen', name: 'Replace the refrigerator water filter', every: 6, unit: 'month' });
  assert.equal(alarms?.every, 1);
  assert.equal(alarms?.unit, 'month');
  assert.equal(dryer?.unit, 'year');
  assert.equal(heater?.unit, 'year');
  assert.match(readFileSync(new URL('../../project.yml', import.meta.url), 'utf8'), /house-chores\.json/);
  assert.match(readFileSync(new URL('../../Dear/Integrations/House.swift', import.meta.url), 'utf8'), /house-chores/);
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
