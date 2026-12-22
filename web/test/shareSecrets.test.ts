import test from 'node:test';
import assert from 'node:assert/strict';
import { findSecretSpans, splitSecretSegments, shareFilename } from '../src/shareSecrets.ts';

test('findSecretSpans detects labeled passwords, PINs, door codes, and API tokens', () => {
  const body = [
    'Wi-Fi password: `Gr33n-Tree!9`',
    'Door code: 4821#',
    'GitHub token: ghp_abcdefghijklmnopqrstuvwxyz0123456789',
    'Your password is required to be changed soon.',
  ].join('\n');

  const spans = findSecretSpans(body);
  assert.deepEqual(
    spans.map(s => ({ value: s.value, kind: s.kind })),
    [
      { value: 'Gr33n-Tree!9', kind: 'password' },
      { value: '4821#', kind: 'pin' },
      { value: 'ghp_abcdefghijklmnopqrstuvwxyz0123456789', kind: 'apiKey' },
    ],
  );
});

test('splitSecretSegments preserves exact text for Cmd/Ctrl+A copy fallback', () => {
  const body = 'Notes:\nPIN: 9042\nAPI key: sk_test_1234567890abcdef1234\nDone.';
  const segments = splitSecretSegments(body);
  assert.equal(segments.map(s => s.text).join(''), body);
  const secrets = segments.filter(s => s.kind === 'secret');
  assert.equal(secrets.length, 2);
  assert.equal(secrets[0].text, '9042');
  assert.equal(secrets[1].text, 'sk_test_1234567890abcdef1234');
});

test('findSecretSpans ignores non-Luhn numbers and detects valid Luhn cards', () => {
  const body = 'Order 4111 1111 1111 1112 vs card 4111 1111 1111 1111';
  const spans = findSecretSpans(body);
  assert.equal(spans.length, 1);
  assert.equal(spans[0].kind, 'card');
  assert.equal(spans[0].value, '4111 1111 1111 1111');
});

test('shareFilename sanitizes titles into safe markdown filenames', () => {
  assert.equal(shareFilename('Guest Wi-Fi / Door Codes'), 'Guest-Wi-Fi-Door-Codes.md');
  assert.equal(shareFilename('   '), 'shared-note.md');
  assert.equal(shareFilename('***'), 'shared-note.md');
});
