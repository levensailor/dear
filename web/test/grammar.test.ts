import assert from 'node:assert/strict';
import test from 'node:test';
import { applyGrammarFix, issueAtOffset, maskForGrammar, readGrammarEnabled, saveGrammarEnabled } from '../src/grammar.ts';

test('grammar check defaults to on and persists changes', () => {
  const store = new Map<string, string>();
  const jar = {
    getItem: (key: string) => store.get(key) ?? null,
    setItem: (key: string, value: string) => { store.set(key, value); },
  };
  assert.equal(readGrammarEnabled(jar), true);
  saveGrammarEnabled(jar, false);
  assert.equal(readGrammarEnabled(jar), false);
  saveGrammarEnabled(jar, true);
  assert.equal(readGrammarEnabled(jar), true);
});

test('maskForGrammar blanks front matter, fenced code blocks, and inline code without shifting offsets', () => {
  const doc = [
    '---',
    'title: My teh note',
    '---',
    '',
    'This is an test with `teh inline` code.',
    '',
    '```ts',
    'const teh = "an test";',
    '```',
    '',
    '~~~',
    'an other fenced block',
    '~~~',
    '',
    'Final sentence.',
  ].join('\n');

  const masked = maskForGrammar(doc);
  assert.equal(masked.length, doc.length);
  assert.equal(masked.split('\n').length, doc.split('\n').length);

  // Front matter is blanked
  assert.equal(masked.includes('title:'), false);
  // Fenced code blocks are blanked
  assert.equal(masked.includes('const teh'), false);
  assert.equal(masked.includes('an other fenced block'), false);
  // Inline code is blanked
  assert.equal(masked.includes('teh inline'), false);
  // Prose outside code and front matter is preserved at exact offsets
  const prose = 'This is an test';
  assert.equal(masked.indexOf(prose), doc.indexOf(prose));
  const tail = 'Final sentence.';
  assert.equal(masked.indexOf(tail), doc.indexOf(tail));
});

test('applyGrammarFix replaces, removes, and inserts after the issue span', () => {
  assert.equal(
    applyGrammarFix('This is an test.', { start: 8, end: 10 }, { kind: 'replace', text: 'a', label: 'a' }),
    'This is a test.',
  );
  assert.equal(
    applyGrammarFix('The the cat.', { start: 4, end: 8 }, { kind: 'remove', text: '', label: 'Remove' }),
    'The cat.',
  );
  assert.equal(
    applyGrammarFix('Hello world', { start: 5, end: 5 }, { kind: 'insert_after', text: ',', label: 'Insert ","' }),
    'Hello, world',
  );
});

test('issueAtOffset matches caret positions inside an issue span', () => {
  const issues = [
    { start: 8, end: 10, message: 'Use "a"', kind: 'Grammar', suggestions: [] },
  ];
  assert.equal(issueAtOffset(issues, 7), undefined);
  assert.equal(issueAtOffset(issues, 8)?.start, 8);
  assert.equal(issueAtOffset(issues, 9)?.start, 8);
  assert.equal(issueAtOffset(issues, 10)?.start, 8);
  assert.equal(issueAtOffset(issues, 11), undefined);
});
