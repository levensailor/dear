import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { noteFromFields } from '../src/library.ts';
import { extraWelcomeGuides, isStockWelcome, isWelcomeGuide, seedsWelcome, stockWelcome, WELCOME_ID, welcomeSlice } from '../src/welcome.ts';

const guide = readFileSync(new URL('../../shared/welcome.md', import.meta.url), 'utf8');

test('the welcome guide shows one device and keeps the introduction', () => {
  const web = welcomeSlice(guide, 'web');
  const mac = welcomeSlice(guide, 'macos');
  const ios = welcomeSlice(guide, 'ios');
  assert.match(web, /^# Welcome to Dear/);
  assert.match(web, /Sign in with Apple/);
  assert.doesNotMatch(web, /Visual Studio Code/);
  assert.match(mac, /Visual Studio Code/);
  assert.match(mac, /Sparkle/);
  assert.doesNotMatch(mac, /Sign in with Apple/);
  assert.match(ios, /Face ID/);
  assert.doesNotMatch(ios, /Sparkle/);
  assert.doesNotMatch(ios, /Dev folder integration is only on the Mac/);
  for (const page of [web, mac, ios]) {
    assert.match(page, /github.com\/levensailor\/dear\/issues/);
    assert.match(page, /## Authentication/);
    assert.match(page, /## Security/);
    assert.match(page, /## Runtime/);
    assert.match(page, /## Repository and contributing/);
    assert.match(page, /## Bugs and features/);
  }
});

test('headings in the guide do not become tags', () => {
  const note = noteFromFields('DEAF0000-0000-4000-8000-000000000001', 'Welcome to Dear.md', guide, 1, false);
  assert.equal(note.title, 'Welcome to Dear');
  assert.deepEqual(note.tags, []);
});

test('only the old checklist counts as the stock welcome', () => {
  assert.equal(isStockWelcome(`${stockWelcome}\n`), true);
  assert.equal(isStockWelcome(guide), false);
});

test('the guide no longer offers the retired Lyrics integration', () => {
  for (const device of ['web', 'macos', 'ios'] as const) {
    assert.doesNotMatch(welcomeSlice(guide, device), /### Lyrics|lyrics site/i);
  }
});

test('only a library with no notes at all, Trash included, gets the guide', () => {
  assert.equal(seedsWelcome([]), true);
  assert.equal(seedsWelcome([noteFromFields('A', 'Groceries.md', '# Groceries\n', 1, false)]), false);
  assert.equal(seedsWelcome([noteFromFields('B', '_Trash/Old.md', '# Old\n', 1, false)]), false);
});

test('a guide is a copy of the device guide, not any note with the same title', () => {
  assert.equal(isWelcomeGuide(noteFromFields('C', 'Welcome to Dear 3.md', guide, 1, false)), true);
  assert.equal(isWelcomeGuide(noteFromFields('D', 'Welcome to Dear.md', '# Welcome to Dear\n\nMy own note.\n', 1, false)), false);
  assert.equal(isWelcomeGuide(noteFromFields(WELCOME_ID, 'Welcome to Dear.md', '# Welcome to Dear\n', 1, false)), true);
});

test('extra guide copies go to the Trash, and every device keeps the same one', () => {
  const copies = ['F75A0045-0376-4DE5-A1AA-12E85C08EA89', '88A3B3D9-664E-4343-8FD6-337340EBD189', 'DF6698ED-CD92-4554-B0C7-1105C9FC0082']
    .map((id, index) => noteFromFields(id, `Welcome to Dear ${index + 2}.md`, guide, index, false));
  const own = noteFromFields('00000000-0000-4000-8000-000000000000', 'Welcome to Dear.md', '# Welcome to Dear\n\nMine.\n', 9, false);
  assert.deepEqual(extraWelcomeGuides([...copies, own]).sort(), ['DF6698ED-CD92-4554-B0C7-1105C9FC0082', 'F75A0045-0376-4DE5-A1AA-12E85C08EA89']);
  assert.deepEqual(extraWelcomeGuides([...copies].reverse()).sort(), extraWelcomeGuides(copies).sort());
  const fixed = noteFromFields(WELCOME_ID, 'Welcome to Dear.md', guide, 0, false);
  assert.deepEqual(extraWelcomeGuides([fixed, ...copies]).sort(), copies.map(note => note.id).sort());
  assert.deepEqual(extraWelcomeGuides([copies[0]]), []);
});
