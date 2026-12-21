import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { folderName } from '../src/library.ts';
import { noteKind } from '../src/cloudSchema.ts';
import { fillPrompt, isPromptsFolder, promptBody, promptVariables, readPrompt } from '../src/prompts.ts';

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
