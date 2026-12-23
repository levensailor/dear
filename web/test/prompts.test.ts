import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { folderName } from '../src/library.ts';
import { noteKind } from '../src/cloudSchema.ts';
import { addPromptResult, clipFor, fillPrompt, isPromptsFolder, promptBody, promptResults, promptVariables, readPrompt, resultCandidate } from '../src/prompts.ts';

type Fixtures = {
  variables: { template: string; names: string[] }[];
  fills: { template: string; values: Record<string, string>; text: string }[];
  bodies: { title: string; template: string; body: string }[];
  reads: { title: string; body: string; prompt: { title: string; template: string } }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/prompt-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

test('a prompt lists each {{variable}} once, in order, the same as the Mac and iPhone', () => {
  for (const row of fixtures.variables) assert.deepEqual(promptVariables(row.template), row.names, row.template);
});

test('copy fills the variables that have a value and leaves the rest as written', () => {
  for (const row of fixtures.fills) assert.equal(fillPrompt(row.template, row.values), row.text, row.template);
});

test('a prompt note keeps its title as the heading and the template below it', () => {
  for (const row of fixtures.bodies) assert.equal(promptBody(row.title, row.template), row.body, JSON.stringify(row.title));
  for (const row of fixtures.reads) assert.deepEqual(readPrompt(row), row.prompt, JSON.stringify(row.body));
  const round = readPrompt({ title: 'Email', body: promptBody('Email', 'Hi {{name}}\n\nThanks') });
  assert.deepEqual(round, { title: 'Email', template: 'Hi {{name}}\n\nThanks' });
});

test('Prompts is an integration folder that a person cannot name by hand', () => {
  assert.equal(isPromptsFolder('Prompts', ['Prompts']), true);
  assert.equal(isPromptsFolder('Prompts 2/Work', ['Prompts 2']), true);
  assert.equal(isPromptsFolder('Prompts', []), false);
  assert.equal(isPromptsFolder('My Prompts', ['My Prompts']), false);
  assert.equal(folderName('Prompts'), undefined);
  assert.equal(folderName('Prompts 2'), undefined);
  assert.equal(folderName('Prompt ideas'), 'Prompt ideas');
  assert.equal(noteKind('Prompts/Email.md', '# Email'), 'prompt');
});

type ResultFixtures = {
  results: { body: string; results: string }[];
  resultBodies: { title: string; template: string; results: string; body: string }[];
  resultEntries: { previous: string; stamp: string; values: [string, string][]; text: string; results: string }[];
  resultCandidates: { copied: string; at: number; clips: { text: string; at: number }[]; text: string | null }[];
  clipMatches: { name: string; clips: string[]; text: string | null }[];
};

const more = fixtures as unknown as ResultFixtures;

test('saved results sit under a Results heading that the template leaves out, the same as the Mac and iPhone', () => {
  for (const row of more.results) assert.equal(promptResults(row.body), row.results, JSON.stringify(row.body));
  for (const row of more.resultBodies) assert.equal(promptBody(row.title, row.template, row.results), row.body, JSON.stringify(row.results));
  for (const row of more.resultEntries) assert.equal(addPromptResult(row.previous, row.stamp, row.values, row.text), row.results, row.stamp);
  const body = promptBody('Email', 'Hi {{name}}', addPromptResult('', '2026-12-22 08:50', [['name', 'Sam']], 'Hello Sam'));
  assert.deepEqual(readPrompt({ title: 'Email', body }), { title: 'Email', template: 'Hi {{name}}' });
  assert.equal(promptResults(body), '### 2026-12-22 08:50\n\n- **name**: Sam\n\nHello Sam');
});

test('the next long copy within ten minutes of a prompt copy is offered as its result', () => {
  for (const row of more.resultCandidates) {
    assert.equal(resultCandidate({ text: row.copied, at: row.at }, row.clips) ?? null, row.text, JSON.stringify(row.clips));
  }
});

test('a variable named for an email, link, error, or code fills from matching clipboard text', () => {
  for (const row of more.clipMatches) assert.equal(clipFor(row.name, row.clips) ?? null, row.text, row.name);
});
