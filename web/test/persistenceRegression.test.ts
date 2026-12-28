import assert from 'node:assert/strict';
import test from 'node:test';
import { cacheAppearance, chromeStyles, defaults, readCachedAppearance, switchDesignSystem, type Appearance } from '../src/appearance.ts';
import { clipboardLimit, clipboardPayloadLimit, clearClips, copyStoredClip, encodeClipboard, fitClipboard, loadBook, mergeClipboard, parseClipboard, readClipboard, rememberClip, subscribeClipboard } from '../src/clipboard.ts';
import { exportFragment } from '../src/exportNote.ts';

function globals(t: test.TestContext, values: Record<string, unknown>) {
  for (const [key, value] of Object.entries(values)) {
    const original = Object.getOwnPropertyDescriptor(globalThis, key);
    Object.defineProperty(globalThis, key, { configurable: true, writable: true, value });
    t.after(() => {
      if (original) Object.defineProperty(globalThis, key, original);
      else Reflect.deleteProperty(globalThis, key);
    });
  }
}

test('HTML export keeps single line breaks inside paragraphs, lists, and quotes', () => {
  assert.equal(exportFragment('one\ntwo\nthree\n\nfour'), '<p>one<br/>\ntwo<br/>\nthree</p>\n<p>four</p>');
  assert.equal(exportFragment('> one\n> two'), '<blockquote>\n<p>one<br/>\ntwo</p>\n</blockquote>');
  assert.equal(exportFragment('- one\n  two'), '<ul>\n<li>one<br/>\ntwo</li>\n</ul>');
  assert.equal(exportFragment('one  \ntwo'), '<p>one<br/>\ntwo</p>');
  assert.equal(exportFragment(''), '');
});

test('HTML export preserves code block contents alongside paragraph line breaks', () => {
  const html = exportFragment('one\ntwo\n\n```\nfirst <tag>\nsecond\n```\n\n| A | B |\n| - | - |\n| 1 | 2 |');
  assert.ok(html.startsWith('<p>one<br/>\ntwo</p>'));
  assert.ok(html.includes('<pre><code>first &lt;tag&gt;\nsecond\n</code></pre>'));
  assert.equal((html.match(/<br\s*\/?>/g) ?? []).length, 1);
  assert.ok(html.includes('<td>1</td>'));
});

test('sample and signed-in appearance caches remain separate and recover from corruption', t => {
  const values = new Map<string, string>();
  globals(t, { localStorage: {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => { values.set(key, value); },
  } });
  assert.equal(readCachedAppearance(), undefined);
  cacheAppearance({ ...defaults, accentColor: '#112233' });
  cacheAppearance(switchDesignSystem(defaults, 'nike'), true);
  assert.equal(readCachedAppearance()?.chromeStyle, 'liquid');
  assert.equal(readCachedAppearance()?.accentColor, '#112233');
  assert.equal(readCachedAppearance(true)?.chromeStyle, 'nike');

  values.set('dear.sample.appearance', '{broken');
  assert.equal(readCachedAppearance(true), undefined);
  assert.equal(readCachedAppearance()?.accentColor, '#112233');
  cacheAppearance(defaults, true);
  assert.equal(readCachedAppearance(true)?.chromeStyle, 'liquid');
});

test('unavailable storage does not prevent changing appearance or reading clipboard history', t => {
  const original = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
  Object.defineProperty(globalThis, 'localStorage', {
    configurable: true,
    get() { throw new Error('Storage disabled'); },
  });
  t.after(() => {
    if (original) Object.defineProperty(globalThis, 'localStorage', original);
    else Reflect.deleteProperty(globalThis, 'localStorage');
  });
  assert.doesNotThrow(() => cacheAppearance(defaults));
  assert.equal(readCachedAppearance(), undefined);
  assert.deepEqual(loadBook().items, []);
});

test('switching through every design system preserves unrelated settings and the original object', () => {
  const original = { ...defaults, accentColor: '#123456', sectionOpacity: 40, opacityScope: 'menus' as const, userFolders: ['Work'] };
  const before = structuredClone(original);
  let current: Appearance = original;
  for (const style of [...chromeStyles, 'liquid' as const]) {
    current = switchDesignSystem(current, style);
    assert.equal(current.accentColor, original.accentColor);
    assert.equal(current.sectionOpacity, 40);
    assert.equal(current.opacityScope, 'menus');
    assert.deepEqual(current.userFolders, ['Work']);
  }
  assert.deepEqual(original, before);
  assert.equal(current.fontName, original.fontName);
  assert.equal(current.fontSize, original.fontSize);
  assert.equal(current.lineSpacing, original.lineSpacing);
});

test('clipboard subscribers observe changes until they unsubscribe', t => {
  const values = new Map<string, string>();
  globals(t, { localStorage: {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => { values.set(key, value); },
  } });
  const observed: string[][] = [];
  const unsubscribe = subscribeClipboard(() => observed.push(loadBook().items.map(item => item.text)));
  t.after(unsubscribe);
  rememberClip('first', 100);
  rememberClip('first', 101);
  rememberClip(' ', 102);
  clearClips(undefined, 103);
  assert.deepEqual(observed, [['first'], []]);
  unsubscribe();
  rememberClip('second', 104);
  assert.equal(observed.length, 2);
});

test('clipboard sync drops the oldest text when escaped content exceeds the shared limit', () => {
  const items = Array.from({ length: clipboardLimit }, (_, i) => ({
    id: `00000000-0000-4000-8000-${String(i).padStart(12, '0')}`,
    text: `${i}` + '\u0001'.repeat(10_000),
    at: 1000 - i,
  }));
  const book = { items, removed: [], cleared: 0 };
  const fitted = fitClipboard(book);
  assert.ok(fitted.items.length > 0 && fitted.items.length < items.length);
  assert.deepEqual(fitted.items, items.slice(0, fitted.items.length));
  assert.ok(encodeClipboard(fitted).length <= clipboardPayloadLimit);
  assert.deepEqual(parseClipboard(encodeClipboard(fitted)), fitted);
  assert.equal(book.items.length, clipboardLimit);
  assert.throws(() => parseClipboard('x'.repeat(clipboardPayloadLimit + 1)), /Oversized clipboard/);
  assert.throws(() => parseClipboard('null'), /Invalid clipboard/);
});

test('clipboard deletion records expire after thirty days', () => {
  const now = 100 * 86_400_000;
  const window = 30 * 86_400_000;
  const boundary = '11111111-1111-4111-8111-111111111111';
  const expired = '22222222-2222-4222-8222-222222222222';
  const result = mergeClipboard({
    items: [],
    removed: [{ id: boundary, at: now - window }, { id: expired, at: now - window - 1 }],
    cleared: 0,
  }, undefined, now);
  assert.deepEqual(result.book.removed, [{ id: boundary, at: now - window }]);
});

test('clipboard reads images and keeps copied text when image access fails', async t => {
  let failImages = false;
  const clipboard = {
    readText: async () => 'copied text',
    read: async () => {
      if (failImages) throw new Error('Permission denied');
      return [{ types: ['image/png'], getType: async () => new Blob(['picture'], { type: 'image/png' }) }];
    },
  };
  class Reader {
    result = '';
    onload?: () => void;
    readAsDataURL() {
      this.result = 'data:image/png;base64,cGljdHVyZQ==';
      queueMicrotask(() => this.onload?.());
    }
  }
  globals(t, { navigator: { clipboard }, FileReader: Reader });
  assert.deepEqual(await readClipboard(), { text: 'copied text', image: 'data:image/png;base64,cGljdHVyZQ==' });
  failImages = true;
  assert.deepEqual(await readClipboard(), { text: 'copied text', image: undefined });
  clipboard.readText = async () => { throw new Error('Clipboard denied'); };
  await assert.rejects(readClipboard(), /Clipboard denied/);
});

test('copying a stored image falls back to its text when image copying fails', async t => {
  const written: string[] = [];
  globals(t, { navigator: { clipboard: {
    write: async () => { throw new Error('Image copy denied'); },
    writeText: async (value: string) => { written.push(value); },
  } } });
  const image = 'data:image/png;base64,cGljdHVyZQ==';
  const id = '11111111-1111-4111-8111-111111111111';
  await copyStoredClip({ id, at: 1, text: 'plain' });
  await copyStoredClip({ id, at: 1, text: 'caption', image });
  assert.deepEqual(written, ['plain', 'caption']);
});
