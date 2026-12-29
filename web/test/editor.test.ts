import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { bloodDark, bloodLight, chromeStyle, chromeStyles, defaults, opacityScope, parseAppearance, resolveTheme, sectionOpacity, switchDesignSystem } from '../src/appearance.ts';
import { folderIconCatalog, folderIconDefaults, resolveFolderIconID } from '../src/folderIcons.ts';
import { continueList, formatMarkdown, indentList, toggleTask } from '../src/format.ts';
import { fromSourceText, noteTitle, sourceText, underHeading } from '../src/frontMatter.ts';
import { accountBody, accountFields, accountFileBase, accountRoots, accountSignInURL, compareAccounts, defaultSkillIcon, devProjectName, draggedNoteIDs, folderName, githubRoots, gitlabRoots, isAccountsFolder, isDevFolder, isGithubFolder, isGitlabFolder, isIntegrationNote, isSkillsFolder, joinRepoPath, noteExcerpt, noteFileBase, noteFromFields, repoFromNote, repoRawURL, skillIcon, skillName, skillRoots, splitTitleHeading, starterAccounts, uniquePath, withSkillIcon, withTitle } from '../src/library.ts';
import { skillScaffold, skillSlug } from '../src/share.ts';

test('a title replaces the first line and becomes the file name', () => {
  assert.equal(withTitle('', 'Grocery list'), '# Grocery list\n');
  assert.equal(withTitle('# Old\n\nKeep this', 'Grocery list'), '# Grocery list\n\nKeep this');
  assert.equal(withTitle('Old\n\nKeep this', 'Grocery list'), 'Grocery list\n\nKeep this');
  assert.equal(withTitle('## Old\n', 'Grocery list'), '## Grocery list\n');
  assert.equal(withTitle('---\nicon: book\n---\n# Old\n', 'Grocery list'), '---\nicon: book\n---\n# Grocery list\n');
  assert.equal(noteFileBase('Mortgage/Rent'), 'Mortgage-Rent');
  assert.equal(noteFileBase('   '), 'Untitled');
  assert.equal(noteFromFields('N', 'Grocery list.md', withTitle('', 'Grocery list'), 1, false).title, 'Grocery list');
  const headed = '\n# Top10movies\n\nEyes Wide Shut\n';
  const split = splitTitleHeading(headed);
  assert.equal(split.prefix + split.rest, headed);
  assert.equal(split.prefix, '\n# Top10movies\n');
  assert.equal(splitTitleHeading('Eyes Wide Shut\n').prefix, '');
  assert.equal(splitTitleHeading('# Only\n').prefix + splitTitleHeading('# Only\n').rest, '# Only\n');
});

test('typing under a heading-only title with no trailing newline keeps the title', () => {
  const body = '# Heading only';
  assert.equal(sourceText(body), '');
  let typed = body;
  for (const key of 'Body text') typed = fromSourceText(typed, sourceText(typed) + key);
  assert.equal(typed, '# Heading only\nBody text');
  assert.equal(noteTitle(typed), 'Heading only');
  assert.equal(sourceText(typed), 'Body text');
  assert.equal(fromSourceText(body, ''), body);
  assert.equal(fromSourceText('---\ntags: [a]\n---\n# Heading only', '---\ntags: [a]\n---\nB'), '---\ntags: [a]\n---\n# Heading only\nB');
  assert.equal(underHeading('# Title\n', 'Text'), '# Title\nText');
  assert.equal(underHeading('', 'Text'), 'Text');
});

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
  assert.deepEqual(continueList('- [ ] Milk', 10), { text: '- [ ] Milk\n- [ ] ', caret: 17 });
  assert.deepEqual(continueList('- Eggs', 6), { text: '- Eggs\n- ', caret: 9 });
  assert.deepEqual(continueList('- [ ] ', 6), { text: '', caret: 0 });
  assert.equal(continueList('- [ ] Milk', 4), undefined);
  assert.deepEqual(indentList('- Milk\n- ', 9, false), { text: '- Milk\n  - ', caret: 11 });
  assert.deepEqual(indentList('- Milk\n  - Eggs', 15, true), { text: '- Milk\n- Eggs', caret: 13 });
  assert.equal(indentList('- Milk', 6, false), undefined);
});

test('validates shared appearance, rejects invalid CSS and resolves system mode', () => {
  assert.equal(resolveTheme(defaults, true).id, 'dear-dark');
  const custom = { ...resolveTheme(defaults, false), id: 'custom-test', name: 'Test copy', isCustom: true };
  const payload = { ...defaults, customThemes: [custom], themeID: custom.id };
  assert.deepEqual(parseAppearance(JSON.stringify(payload)), { ...payload, themeID: 'system' });
  assert.throws(() => parseAppearance(JSON.stringify({ ...payload, customThemes: [{ ...custom, accent: 'url(https://example.com)' }] })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, fontSize: 999 })));
});

test('legacy named palettes never override the system or the new accent', () => {
  const missing = { themeID: 'nord', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5 };
  const parsed = parseAppearance(JSON.stringify(missing));
  assert.equal(parsed.chromeStyle, 'liquid');
  assert.equal(chromeStyle(parsed), 'liquid');
  assert.equal(resolveTheme(parsed, false).id, 'dear-light');
  const blood = parseAppearance(JSON.stringify({ ...missing, chromeStyle: 'blood' }));
  assert.equal(blood.themeID, 'system');
  assert.equal(resolveTheme(blood, false).id, 'blood-light');
  assert.equal(resolveTheme(blood, true).id, 'blood-dark');
  assert.equal(bloodLight.accent, '#c22546');
  assert.equal(bloodDark.accent, '#ff718b');
  assert.equal(parseAppearance(JSON.stringify({ ...missing, chromeStyle: 'neon' })).chromeStyle, 'liquid');
  const te = parseAppearance(JSON.stringify({ ...missing, chromeStyle: 'te' }));
  assert.equal(te.chromeStyle, 'te');
  assert.equal(resolveTheme(te, false).id, 'te-light');
  assert.equal(resolveTheme({ ...te, themeID: 'system' }, false).id, 'te-light');
  assert.equal(resolveTheme({ ...te, themeID: 'system' }, true).id, 'te-dark');
  assert.equal(resolveTheme({ ...te, themeID: 'system' }, false).background.toLowerCase(), '#f5f5f5');
  assert.equal(resolveTheme({ ...te, themeID: 'system' }, true).background.toLowerCase(), '#000000');
  for (const style of ['cisco', 'duolingo', 'playstation', 'brutalism', 'bento', 'huggingface', 'miro', 'nike'] as const) {
    const parsed = parseAppearance(JSON.stringify({ ...missing, chromeStyle: style }));
    assert.equal(parsed.chromeStyle, style);
    assert.equal(resolveTheme({ ...parsed, accentColor: '#88c0d0' }, false).accent, '#88c0d0');
    assert.equal(resolveTheme({ ...parsed, themeID: 'system' }, false).id, `${style}-light`);
    assert.equal(resolveTheme({ ...parsed, themeID: 'system' }, true).id, `${style}-dark`);
  }
});

test('manual typography round-trips through the shared payload separately for every system', () => {
  let value = { ...defaults, accentColor: '#bb3355' };
  for (const [index, style] of chromeStyles.entries()) {
    value = { ...switchDesignSystem(value, style), accentColor: '#bb3355', fontName: 'Georgia', fontSize: 11 + index, lineSpacing: index };
  }
  let restored = parseAppearance(JSON.stringify(value));
  for (const [index, style] of chromeStyles.entries()) {
    restored = switchDesignSystem(restored, style);
    assert.equal(restored.fontName, 'Georgia');
    assert.equal(restored.fontSize, 11 + index);
    assert.equal(restored.lineSpacing, index);
    assert.equal(restored.accentColor, '#bb3355');
    assert.equal(restored.typographyBySystem?.[style], undefined);
    assert.equal(switchDesignSystem(restored, style), restored);
  }
  for (const invalid of [{ accentColor: 'red' }, { accentColor: '#abcdef00' }, { typographyBySystem: [] },
    { typographyBySystem: { blood: { fontName: 'System', fontSize: 60, lineSpacing: 2 } } },
    { typographyBySystem: { unknown: defaults } }]) {
    assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, ...invalid })));
  }
});

test('missing opacity loads as 100% Full app and values outside 20–100 step 5 are rejected', () => {
  const missing = { themeID: 'nord', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5 };
  const parsed = parseAppearance(JSON.stringify(missing));
  assert.equal(parsed.sectionOpacity, 100);
  assert.equal(parsed.opacityScope, 'full');
  assert.equal(sectionOpacity(parsed), 100);
  assert.equal(opacityScope(parsed), 'full');
  const chosen = parseAppearance(JSON.stringify({ ...defaults, sectionOpacity: 20, opacityScope: 'menus' }));
  assert.equal(chosen.sectionOpacity, 20);
  assert.equal(chosen.opacityScope, 'menus');
  assert.equal(parseAppearance(JSON.stringify({ ...defaults, sectionOpacity: 55 })).sectionOpacity, 55);
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, sectionOpacity: 15 })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, sectionOpacity: 22 })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, sectionOpacity: 101 })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, sectionOpacity: 19 })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, opacityScope: 'windows' })));
});

test('a skill name becomes the folder, the name key, and the tile label', () => {
  assert.equal(skillSlug('research and analysis'), 'research_and_analysis');
  assert.equal(skillSlug('Research & Analysis'), 'research_analysis');
  assert.equal(skillSlug('   '), '');
  const body = skillScaffold('research_and_analysis', 'research_and_analysis');
  assert.match(body, /^name: research_and_analysis$/m);
  assert.match(body, /^# research_and_analysis$/m);
  assert.match(body, /^## Objective$/m);
  assert.equal(skillName(body), 'research_and_analysis');
  assert.equal(noteFromFields('S', 'Skills/research_and_analysis.md', body, 1, false).title, 'research_and_analysis');
  assert.equal(skillIcon(body), undefined);
  assert.equal(skillIcon(skillScaffold('review', 'review', 'music')), 'music');
  assert.equal(skillIcon('---\nicon: "✨"\n---\n# Spark\n'), '✨');
  assert.equal(isSkillsFolder('Skills', ['Skills']), true);
  assert.equal(isSkillsFolder('Skills 2', ['Skills 2']), true);
  assert.equal(isSkillsFolder('GitHub', ['GitHub']), false);
  assert.equal(isSkillsFolder('Skills', []), false);
  assert.deepEqual(skillRoots(['Skills/a.md', 'Notes', 'Skills 2/b', 'Skills/c', 'GitHub/repo']), ['Skills', 'Skills 2']);
  assert.equal(isGithubFolder('GitHub', ['GitHub']), true);
  assert.equal(isGithubFolder('GitHub', []), false);
  assert.deepEqual(githubRoots(['GitHub/ciscoaxl.md', 'Notes', 'GitHub 2/other.md']), ['GitHub', 'GitHub 2']);
  const repo = repoFromNote('ciscoaxl', '<!-- dear-repo {"fullName":"levensailor/ciscoaxl","language":"Python","stars":96,"forks":45,"visibility":"public","homepage":"https://dearnotes.app"} -->\n# ciscoaxl\n\n<https://github.com/levensailor/ciscoaxl>\n\n> Python SDK for Cisco CUCM AXL API\n');
  assert.equal(repo.name, 'ciscoaxl');
  assert.equal(repo.fullName, 'levensailor/ciscoaxl');
  assert.equal(repo.detail, 'Python SDK for Cisco CUCM AXL API');
  assert.equal(repo.language, 'Python');
  assert.equal(repo.stars, 96);
  assert.equal(repo.visibility, 'public');
  assert.equal(noteFromFields('R', 'GitHub/ciscoaxl.md', '# ciscoaxl\n\n<https://github.com/org/ciscoaxl>\n\n> A library\n', 1, false).title, 'ciscoaxl');
  assert.equal(joinRepoPath('docs', '../img.png'), 'img.png');
  assert.equal(joinRepoPath('docs', './a/b.md'), 'docs/a/b.md');
  assert.equal(joinRepoPath('', 'https://dearnotes.app'), null);
  assert.equal(joinRepoPath('', '<docs/a.md>'), 'docs/a.md');
  assert.equal(repoRawURL('levensailor/ciscoaxl', 'main', 'docs/a b.md'), 'https://raw.githubusercontent.com/levensailor/ciscoaxl/main/docs/a%20b.md');
  assert.deepEqual(gitlabRoots(['GitLab/dialops.md', 'Notes', 'GitLab 2/other.md']), ['GitLab', 'GitLab 2']);
  assert.equal(isGitlabFolder('GitLab', ['GitLab']), true);
  assert.equal(isGitlabFolder('GitHub', ['GitHub']), false);
  const project = repoFromNote('dialops', '# dialops\n\n<https://gitlab.com/levensailor/dialops>\n\n> Telephony control\n<!-- dear-repo {"fullName":"levensailor/dialops","host":"gitlab","namespace":"Jeff Levensailor","role":"Owner","stars":0,"forks":1,"issues":0,"mergeRequests":2,"pipeline":"success","visibility":"private","created":"2026-11-20T00:00:00Z"} -->\n');
  assert.equal(project.host, 'gitlab');
  assert.equal(project.namespace, 'Jeff Levensailor');
  assert.equal(project.role, 'Owner');
  assert.equal(project.pipeline, 'success');
  assert.equal(project.mergeRequests, 2);
  assert.equal(project.name, 'dialops');
  assert.equal(uniquePath([], 'Skills', 'research_and_analysis'), 'Skills/research_and_analysis.md');
  assert.equal(defaultSkillIcon, 'file-text');
  const named = skillScaffold('research_and_analysis', 'research_and_analysis');
  assert.match(withSkillIcon(named, 'lightbulb'), /^icon: lightbulb\nname: research_and_analysis$/m);
  assert.match(withSkillIcon(withSkillIcon(named, 'lightbulb'), 'music'), /^icon: music$/m);
  assert.equal(withSkillIcon(withSkillIcon(named, 'music'), 'star').match(/^icon:/gm)?.length, 1);
  assert.match(withSkillIcon('# Loose note\n', 'star'), /^---\nicon: star\n---\n\n# Loose note/);
});

test('strips Markdown syntax noise from note list excerpts', () => {
  const sample = '# Studio\n\nIdeas for *making* the workspace quieter.\n\n| Next | Later |\n| --- | --- |\n| Desk lamp | Shelves |\n\nSee [[Reading List|Books]].';
  assert.equal(noteExcerpt(sample), 'Ideas for making the workspace quieter. Next Later Desk lamp Shelves See Books.');
});

test('keeps unified folder icon catalog in exact parity across JSON, Web, and Swift', () => {
  const shared = JSON.parse(readFileSync(new URL('../../shared/folder-icons.json', import.meta.url), 'utf8')) as {
    defaults: Record<string, string>;
    icons: { id: string; label: string; paths: string[]; viewBox?: string; fill?: true }[];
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
    if (spec.fill && spec.viewBox) {
      const [, , width, height] = spec.viewBox.split(' ');
      assert.ok(swift.includes(`boxWidth: ${width}, boxHeight: ${height}, filled: true`), `Missing Swift fill box for ${spec.id}`);
    }
  }
  assert.ok(shared.icons.some(icon => icon.id === 'fa-gitlab' && icon.fill));
  assert.ok(shared.icons.some(icon => icon.id === 'fa-github' && icon.viewBox === '0 0 496 512'));
  assert.ok(shared.icons.some(icon => icon.id === 'fa-openai'));
});

test('a typed folder name is kept, and a note drag is the only drop that counts', () => {
  assert.equal(folderName('  Recipes  '), 'Recipes');
  assert.equal(folderName('Work/Today'), 'Work-Today');
  assert.equal(folderName('Skills'), undefined);
  assert.equal(folderName('GitHub 2'), undefined);
  assert.deepEqual(draggedNoteIDs('dear-notes:\nproject\nreading'), ['project', 'reading']);
  assert.deepEqual(draggedNoteIDs('project'), []);
});

test('resolves and validates synced folder icons with safe fallbacks', () => {
  assert.equal(resolveFolderIconID('Songs'), 'music');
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
  assert.deepEqual(parseAppearance(JSON.stringify({ ...defaults, userFolders: ['Recipes', 'House Projects'] })).userFolders, ['Recipes', 'House Projects']);
  assert.deepEqual(parseAppearance(JSON.stringify({ ...defaults, userFolders: ['Skills', 'Prompts', 'Recipes'] })).userFolders, ['Recipes']);
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, userFolders: ['Bad/Name'] })));
  assert.throws(() => parseAppearance(JSON.stringify({ ...defaults, userFolders: ['Recipes', 'recipes'] })));
});

test('a dev folder names its projects from the folder path', () => {
  assert.equal(isDevFolder('Dev', ['Dev']), true);
  assert.equal(isDevFolder('Dev 2', ['Dev 2']), true);
  assert.equal(isDevFolder('Notes', ['Notes']), false);
  assert.equal(devProjectName('dialops', '# dialops\n\n`~/dev/dialops`\n'), 'dialops');
  assert.equal(devProjectName('dear', '# dear\n\n`/Users/me/dev/dear`\n'), 'dear');
  assert.equal(devProjectName('plain', '# plain\n'), 'plain');
});

test('an account note keeps its bill fields and stays out of the library folders', () => {
  assert.equal(isAccountsFolder('Accounts', ['Accounts']), true);
  assert.equal(isAccountsFolder('Accounts 2', ['Accounts 2']), true);
  assert.equal(isAccountsFolder('Accounts', []), false);
  assert.deepEqual(accountRoots(['Accounts/Power.md', 'Notes', 'Accounts 2/Water.md']), ['Accounts', 'Accounts 2']);
  assert.deepEqual(starterAccounts, ['Power', 'Water', 'Mortgage/Rent', 'Gym', 'Internet']);
  assert.ok(compareAccounts('Gym', 'Power') > 0);
  assert.ok(compareAccounts('Power', 'Phone') < 0);
  assert.equal(accountFileBase('Mortgage/Rent'), 'Mortgage-Rent');
  const body = accountBody({ name: 'Power', provider: 'Progress Energy', account: '123456', signin: 'https://example.com', autopay: true, bill: '142.18' });
  const note = noteFromFields('P', 'Accounts/Power.md', body, 1, false);
  assert.equal(note.title, 'Power');
  assert.equal(isIntegrationNote(note, ['Accounts']), true);
  const fields = accountFields(note.title, body);
  assert.equal(fields.provider, 'Progress Energy');
  assert.equal(fields.account, '123456');
  assert.equal(fields.signin, 'https://example.com');
  assert.equal(fields.autopay, true);
  assert.equal(fields.bill, '142.18');
  assert.equal(accountSignInURL(fields.signin), 'https://example.com/');
  assert.equal(accountSignInURL('not a url'), undefined);
});
