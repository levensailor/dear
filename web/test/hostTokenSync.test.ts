import assert from 'node:assert/strict';
import test from 'node:test';
import { encodeHostTokenBook, mergeBooks, mergeSlot, parseHostTokenBook } from '../src/hostTokenSync.ts';
import type { HostTokenBook } from '../src/hostTokens.ts';

const remote: HostTokenBook = {
  gitlab: { 'https://gitlab.com': { token: 'glpat-from-mac', modified: 5000 } },
};

test('an empty browser takes the token already saved on another device', () => {
  const merged = mergeBooks({ gitlab: {} }, remote, 9000, false);
  assert.equal(merged.book.gitlab['https://gitlab.com'].token, 'glpat-from-mac');
  assert.equal(merged.writeLocal, true);
  assert.equal(merged.writeRemote, false);
});

test('a browser token saved before sync yields to the iCloud copy', () => {
  const local: HostTokenBook = { gitlab: { 'https://gitlab.com': { token: 'glpat-old-browser', modified: 0 } } };
  const merged = mergeBooks(local, remote, 9000, false);
  assert.equal(merged.book.gitlab['https://gitlab.com'].token, 'glpat-from-mac');
  assert.equal(merged.writeRemote, false);
});

test('a token saved later on this device replaces the iCloud copy', () => {
  const local: HostTokenBook = { gitlab: { 'https://gitlab.com': { token: 'glpat-just-saved', modified: 8000 } } };
  const merged = mergeBooks(local, remote, 9000, false);
  assert.equal(merged.book.gitlab['https://gitlab.com'].token, 'glpat-just-saved');
  assert.equal(merged.writeLocal, false);
  assert.equal(merged.writeRemote, true);
});

test('a Keychain token with no timestamp is published over a different iCloud token', () => {
  const local: HostTokenBook = { gitlab: { 'https://gitlab.com': { token: 'glpat-keychain', modified: 0 } } };
  const merged = mergeSlot(local.gitlab['https://gitlab.com'], remote.gitlab['https://gitlab.com'], 9000, true);
  assert.equal(merged.slot?.token, 'glpat-keychain');
  assert.equal(merged.slot?.modified, 9000);
  assert.equal(merged.writeRemote, true);
});

test('revoking a token is newer than the saved one', () => {
  const local: HostTokenBook = { gitlab: { 'https://gitlab.com': { token: '', modified: 9000 } } };
  const merged = mergeBooks(local, remote, 9000, false);
  assert.equal(merged.book.gitlab['https://gitlab.com'].token, '');
  assert.equal(merged.writeRemote, true);
});

test('the private token record round-trips and rejects a token written into the wrong shape', () => {
  const book: HostTokenBook = {
    github: { token: 'ghp_example', modified: 10 },
    gitlab: { 'https://gitlab.com': { token: 'glpat-example', modified: 11 } },
  };
  assert.deepEqual(parseHostTokenBook(encodeHostTokenBook(book)), book);
  assert.throws(() => parseHostTokenBook('{"gitlab":{"http://gitlab.com":{"token":"glpat-example","modified":1}}}'));
  assert.throws(() => parseHostTokenBook('{"github":{"token":"has space","modified":1}}'));
});
