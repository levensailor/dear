import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { defaults, parseAppearance, resolveTheme, themes } from '../src/appearance.ts';
import { folderIconCatalog, folderIconDefaults, resolveFolderIconID } from '../src/folderIcons.ts';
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

test('keeps unified folder icon catalog in exact parity across JSON, Web, and Swift', () => {
  const shared = JSON.parse(readFileSync(new URL('../../shared/folder-icons.json', import.meta.url), 'utf8')) as {
    defaults: Record<string, string>;
    icons: { id: string; label: string; paths: string[] }[];
  };
  assert.deepEqual(folderIconDefaults, shared.defaults);
  assert.deepEqual(folderIconCatalog, shared.icons);

  const swift = readFileSync(new URL('../../Dear/Model/FolderIcon.swift', import.meta.url), 'utf8');
  for (const [folder, icon] of Object.entries(shared.defaults)) {
    assert.ok(swift.includes(`"${folder}": "${icon}"`), `Missing Swift default for ${folder}`);
  }
  for (const spec of shared.icons) {
    assert.ok(swift.includes(`id: "${spec.id}", label: "${spec.label}"`), `Missing Swift icon ${spec.id}`);
    for (const d of spec.paths) {
      assert.ok(swift.includes(`"${d}"`), `Missing Swift path for ${spec.id}: ${d}`);
    }
  }
});

test('resolves and validates synced folder icons with safe fallbacks', () => {
  assert.equal(resolveFolderIconID('Crutch'), 'mic');
  assert.equal(resolveFolderIconID('GitLab'), 'git-branch');
  assert.equal(resolveFolderIconID('GitHub'), 'code');
  assert.equal(resolveFolderIconID('Dev'), 'laptop');
  assert.equal(resolveFolderIconID('My Songs', { 'My Songs': 'mic' }), 'mic');
  assert.equal(resolveFolderIconID('Future', { Future: 'future-icon-v9' }), 'folder');

  const withIcons = { ...defaults, folderIcons: { 'My Songs': 'mic', GitLab: 'git-branch' } };
  assert.deepEqual(parseAppearance(JSON.stringify(withIcons)), withIcons);
  const withIntegrations = { ...defaults, integrationFolders: ['Skills', 'GitHub'] };
  assert.deepEqual(parseAppearance(JSON.stringify(withIntegrations)).integrationFolders, ['Skills', 'GitHub']);
  const withoutIcons = { themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5 };
  assert.deepEqual(parseAppearance(JSON.stringify(withoutIcons)).folderIcons, {});
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, folderIcons: { Bad: 'INVALID ICON!' } })));
});
