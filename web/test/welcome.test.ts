import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { folderLabel, noteFromFields } from '../src/library.ts';
import { isStockWelcome, stockWelcome, welcomeSlice } from '../src/welcome.ts';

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

test('a Crutch integration folder is labeled Lyrics', () => {
  assert.equal(folderLabel('Crutch', ['Crutch']), 'Lyrics');
  assert.equal(folderLabel('Crutch 2', ['Crutch 2']), 'Lyrics 2');
  assert.equal(folderLabel('Crutch', []), 'Crutch');
});
