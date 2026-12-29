import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import test from 'node:test';
import fixtures from '../../shared/code-fixtures.json' with { type: 'json' };
import { chromeStyles, defaults, resolveTheme, resolveFlat } from '../src/appearance.ts';
import { canonicalLanguage, codeLanguages, contrastRatio, detectCodeLanguage, highlightToHTML, isLikelyCode, languageShortForm, markdownFenceLanguage, parseFencedBlocks, pastedCodeMarkdown, themeSyntaxColors, tokenizeRoles, wrapInFence } from '../src/code.ts';
import { detectLang } from '../src/langDetect.ts';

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

test('all systems keep code, text, links and primary actions readable with extreme accents', () => {
  for (const chromeStyle of chromeStyles) for (const dark of [false, true]) for (const accentColor of [undefined, '#ffffff', '#000000', '#ffd21e']) {
    const value = { ...defaults, chromeStyle, accentColor };
    const theme = resolveTheme(value, dark);
    assert.ok(contrastRatio(theme.code, theme.codeBackground) >= 4.5, `${theme.id} plain code`);
    for (const color of [theme.secondary, theme.link, theme.tag, theme.quote]) {
      assert.ok(contrastRatio(color, theme.background) >= 4.5, `${theme.id} ${color}`);
    }
    if (chromeStyle !== 'liquid') {
      const flat = resolveFlat(value, dark);
      assert.ok(contrastRatio(flat.buttonText, flat.button) >= 4.5);
    }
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

test('pasted code is wrapped with a Markdown fence language', () => {
  assert.equal(markdownFenceLanguage('javascript'), 'js');
  assert.equal(markdownFenceLanguage('ruby'), 'rb');
  assert.equal(markdownFenceLanguage('html'), 'html');
  assert.equal(languageShortForm('python'), '.py');
  assert.equal(languageShortForm('tsx'), '.tsx');
  assert.equal(languageShortForm('java'), '.java');
  assert.equal(languageShortForm('yaml'), '.yaml');
  const js = 'const greet = (name) => {\n  console.log(name);\n};\n';
  assert.equal(detectLang(js).fence, 'js');
  assert.equal(isLikelyCode(js), true);
  const wrapped = pastedCodeMarkdown(js);
  assert.ok(wrapped?.startsWith('```js\n'));
  assert.equal(pastedCodeMarkdown('Remember to call the dentist tomorrow at 2:30 PM before the flight.'), null);
});
