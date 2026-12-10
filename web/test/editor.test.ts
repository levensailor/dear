import assert from 'node:assert/strict';
import test from 'node:test';
import { defaults, parseAppearance, resolveTheme, themes } from '../src/appearance.ts';
import { formatMarkdown, toggleTask } from '../src/format.ts';
import { noteExcerpt } from '../src/library.ts';

test('matches native source format actions and preserves unselected Markdown', () => {
  const first = formatMarkdown('alpha beta', 2, 2, 'bold');
  assert.deepEqual(first, { text: '**alpha** beta', start: 4, end: 4 });
  assert.equal(formatMarkdown(first.text, first.start, first.end, 'bold').text, 'alpha beta');
  assert.equal(formatMarkdown('**beta**', 3, 3, 'italic').text, '***beta***');
  assert.equal(formatMarkdown('## First\nSecond', 4, 4, '2').text, 'First\nSecond');
  assert.equal(formatMarkdown('one\ntwo', 0, 7, 'checklist').text, '- [ ] one\n- [ ] two');
  assert.equal(formatMarkdown('> one\n> two', 0, 11, 'quote').text, 'one\ntwo');
  assert.equal(formatMarkdown('one\ntwo', 0, 7, 'code').text, '```\none\ntwo\n```');
  assert.match(formatMarkdown('Title', 0, 0, 'table').text, /Title\n\n\| Column 1 \| Column 2 \|/);
  assert.equal(toggleTask('  - [ ] One\n  - [x] Two', 2), '  - [x] One\n  - [x] Two');
});

test('validates shared appearance, rejects invalid CSS and resolves system mode', () => {
  assert.equal(resolveTheme(defaults, true).id, 'dear-dark');
  const custom = { ...themes[0], id: 'custom-test', name: 'Test copy', isCustom: true };
  const payload = { ...defaults, customThemes: [custom], themeID: custom.id };
  assert.deepEqual(parseAppearance(JSON.stringify(payload)), payload);
  assert.throws(() => parseAppearance(JSON.stringify({ ...payload, customThemes: [{ ...custom, accent: 'url(https://example.com)' }] })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, fontSize: 999 })));
});

test('strips Markdown syntax noise from note list excerpts', () => {
  const sample = '# Studio\n\nIdeas for *making* the workspace quieter.\n\n| Next | Later |\n| --- | --- |\n| Desk lamp | Shelves |\n\nSee [[Reading List|Books]].';
  assert.equal(noteExcerpt(sample), 'Ideas for making the workspace quieter. Next Later Desk lamp Shelves See Books.');
});
