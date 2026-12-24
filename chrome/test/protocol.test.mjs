import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildClipMessage, parseClipResult, NATIVE_HOST, STORE_EXTENSION_ID } from '../src/protocol.mjs';

const root = dirname(fileURLToPath(import.meta.url));
const manifestPath = resolve(root, '../dear-bookmarks/manifest.json');
const backgroundPath = resolve(root, '../dear-bookmarks/background.js');

test('buildClipMessage produces the native clip request format', () => {
  const msg = buildClipMessage({
    id: 'clip-123',
    title: '  Example Article  ',
    url: ' https://example.com/post ',
    markdown: '\n# Heading\n\nBody text.\n',
    selection: false,
  });

  assert.deepEqual(msg, {
    type: 'clip',
    id: 'clip-123',
    title: 'Example Article',
    url: 'https://example.com/post',
    markdown: '# Heading\n\nBody text.',
    selection: false,
  });
});

test('buildClipMessage preserves selection flag and rejects empty markdown', () => {
  const msg = buildClipMessage({
    id: 'clip-456',
    title: 'Snippet',
    url: 'https://example.com/post',
    markdown: 'Selected paragraph.',
    selection: true,
  });
  assert.equal(msg.selection, true);

  assert.throws(() => buildClipMessage({ id: 'clip-789', title: 'Empty', url: 'https://example.com', markdown: '   ' }));
  assert.throws(() => buildClipMessage({ id: '', title: 'No ID', url: 'https://example.com', markdown: 'Body' }));
});

test('parseClipResult parses success and failure responses', () => {
  assert.deepEqual(
    parseClipResult({
      type: 'clipResult',
      id: 'clip-123',
      ok: true,
      noteId: '11111111-2222-3333-4444-555555555555',
      title: 'Example Article',
    }),
    {
      id: 'clip-123',
      ok: true,
      noteId: '11111111-2222-3333-4444-555555555555',
      title: 'Example Article',
    },
  );

  assert.deepEqual(
    parseClipResult({
      type: 'clipResult',
      id: 'clip-123',
      ok: false,
      error: 'Library not loaded.',
    }),
    {
      id: 'clip-123',
      ok: false,
      error: 'Library not loaded.',
    },
  );

  assert.equal(parseClipResult({ type: 'tree', nodes: [] }), null);
  assert.equal(parseClipResult({ type: 'clipResult', ok: true }), null);
});

test('manifest requests only bookmarks, nativeMessaging, activeTab, and scripting', () => {
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  assert.deepEqual([...manifest.permissions].sort(), ['activeTab', 'bookmarks', 'nativeMessaging', 'scripting']);
  assert.equal(manifest.host_permissions, undefined);
  assert.equal(manifest.action?.default_popup, 'popup.html');
  assert.ok(typeof manifest.key === 'string' && manifest.key.length > 100);
});

test('background script uses the native host and makes no network requests', () => {
  const bg = readFileSync(backgroundPath, 'utf8');
  assert.ok(bg.includes(`'${NATIVE_HOST}'`));
  assert.equal(/\bfetch\s*\(/.test(bg), false);
  assert.equal(/\bXMLHttpRequest\b/.test(bg), false);
  assert.equal(STORE_EXTENSION_ID, 'aokndmcookanboiiklabmamfancgakoh');
});
