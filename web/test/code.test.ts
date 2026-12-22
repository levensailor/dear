import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import test from 'node:test';
import fixtures from '../../shared/code-fixtures.json' with { type: 'json' };
import { themes } from '../src/appearance.ts';
import { canonicalLanguage, codeLanguages, contrastRatio, detectCodeLanguage, highlightToHTML, isLikelyCode, parseFencedBlocks, themeSyntaxColors, tokenizeRoles, wrapInFence } from '../src/code.ts';

test('code language catalog has all 37 common languages and resolves aliases', () => {
  assert.equal(codeLanguages.length, 37);
  for (const item of fixtures.aliases) {
    assert.equal(canonicalLanguage(item.input), item.expected, `alias ${item.input}`);
  }
});

test('fenced code block parser handles backticks, tildes, nesting, indentation, and copy text', () => {
  for (const item of fixtures.blocks) {
    const blocks = parseFencedBlocks(item.markdown);
    assert.equal(blocks.length, item.expectedCount, item.name);
    assert.equal(blocks[0].language, item.expectedLanguage, item.name);
    assert.equal(blocks[0].copyText, item.expectedCopy, item.name);
  }
});

test('structural code gate rejects all prose samples and accepts code snippets', () => {
  for (const prose of fixtures.detect.prose) {
    assert.equal(isLikelyCode(prose), false, `false positive on prose: ${prose.slice(0, 40)}`);
  }
  let detected = 0;
  for (const sample of fixtures.detect.code) {
    assert.equal(isLikelyCode(sample.text), true, `missed code sample: ${sample.expected}`);
    if (detectCodeLanguage(sample.text) === sample.expected) detected++;
  }
  assert.ok(detected / fixtures.detect.code.length >= 0.9, `expected >=90% language accuracy, got ${detected}/${fixtures.detect.code.length}`);
});

test('tokenizer produces expected semantic roles and escapes HTML safely', () => {
  for (const item of fixtures.tokenize) {
    const roles = tokenizeRoles(item.code, item.language);
    for (const required of item.requiredRoles) {
      assert.ok(roles.includes(required as never), `${item.language} missing role ${required} (got ${roles.join(', ')})`);
    }
  }
  const html = highlightToHTML('<script>alert(1)</script>', 'xml');
  assert.ok(!html.includes('<script>'), 'raw script tag must be escaped');
});

test('vendored highlight.min.js is byte-identical between shared/ and web/public/', () => {
  const shared = readFileSync(resolve(import.meta.dirname, '../../shared/code/highlight.min.js'));
  const webPub = readFileSync(resolve(import.meta.dirname, '../public/code/highlight.min.js'));
  assert.ok(shared.length > 50_000);
  assert.equal(Buffer.compare(shared, webPub), 0);
});

test('every built-in theme syntax role meets WCAG 4.5:1 contrast against codeBackground', () => {
  for (const theme of themes) {
    const syntax = themeSyntaxColors(theme);
    for (const [role, color] of Object.entries(syntax)) {
      const ratio = contrastRatio(color, theme.codeBackground);
      assert.ok(ratio >= 4.5, `${theme.id}.${role} (${color} on ${theme.codeBackground}) contrast ${ratio.toFixed(2)} < 4.5`);
    }
  }
});

test('wrapInFence uses a longer fence when code contains triple backticks', () => {
  const wrapped = wrapInFence('```js\n1\n```', 'markdown');
  assert.ok(wrapped.startsWith('````markdown\n'));
  assert.ok(wrapped.endsWith('\n````'));
});
