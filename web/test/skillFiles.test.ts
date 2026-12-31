import assert from 'node:assert/strict';
import { test } from 'node:test';
import { noteFromFields } from '../src/library.ts';
import { isSkillFileNote, isSkillRootNote, skillCompanions, skillEntries, skillNotePath, skillRelativePath } from '../src/skillFiles.ts';
import { parseSkillURL } from '../src/skillInstall.ts';

const skill = noteFromFields('S1', 'Skills/field-guide.md', '---\nname: field-guide\n---\n\n# Field Guide\n', 1, false);
const script = noteFromFields('S2', 'Skills/field-guide/scripts/validate.py.md', 'print("ok")\n', 1, false);
const nested = noteFromFields('S3', 'Skills/field-guide/references/guidelines.md.md', '# Guidelines\n', 1, false);

test('skill roots stay in the Skills folder and companion files sit underneath', () => {
  assert.equal(isSkillRootNote(skill), true);
  assert.equal(isSkillFileNote(script), true);
  assert.equal(skillRelativePath(skill), 'SKILL.md');
  assert.equal(skillRelativePath(script), 'scripts/validate.py');
  assert.equal(skillNotePath('Skills', 'field-guide', 'scripts/validate.py'), 'Skills/field-guide/scripts/validate.py.md');
  assert.deepEqual(skillCompanions(skill, [skill, script, nested]).map(note => note.id), ['S2', 'S3']);
});

test('the folder navigator lists directories before files', () => {
  const files = ['SKILL.md', 'scripts/validate.py', 'references/guidelines.md'];
  assert.deepEqual(skillEntries(files, '').map(entry => entry.name), ['references', 'scripts', 'SKILL.md']);
  assert.deepEqual(skillEntries(files, 'scripts').map(entry => entry.name), ['validate.py']);
});

test('skill URLs resolve to a GitHub folder, a GitLab folder, or a SKILL.md file', () => {
  assert.deepEqual(parseSkillURL('https://github.com/anthropics/skills/tree/main/skills/pdf'), {
    kind: 'github', owner: 'anthropics', repo: 'skills', ref: 'main', path: 'skills/pdf',
  });
  assert.deepEqual(parseSkillURL('https://github.com/anthropics/skills/blob/main/skills/pdf/SKILL.md'), {
    kind: 'github', owner: 'anthropics', repo: 'skills', ref: 'main', path: 'skills/pdf',
  });
  assert.deepEqual(parseSkillURL('https://raw.githubusercontent.com/anthropics/skills/main/skills/pdf/SKILL.md'), {
    kind: 'github', owner: 'anthropics', repo: 'skills', ref: 'main', path: 'skills/pdf',
  });
  assert.deepEqual(parseSkillURL('https://gitlab.com/group/skills/-/tree/main/pdf'), {
    kind: 'gitlab', origin: 'https://gitlab.com', project: 'group/skills', ref: 'main', path: 'pdf',
  });
  assert.equal(parseSkillURL('https://example.com/team/SKILL.md').kind, 'raw');
});
