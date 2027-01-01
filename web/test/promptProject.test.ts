import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { catalogFor, mergeConfig, missingRequired, summaries } from '../src/promptCatalog.ts';
import { compilePrompt, readPromptNote, promptNoteBody } from '../src/promptProject.ts';

const fixtures = JSON.parse(readFileSync(new URL('../../shared/prompt-compile-fixtures.json', import.meta.url), 'utf8')) as {
  cases: {
    name: string;
    title: string;
    body: string;
    context: { kind: 'link' | 'document' | 'api-doc'; value: string }[];
    identities: Parameters<typeof compilePrompt>[4];
    config: Record<string, unknown>;
    prompt: string;
    summaries: Record<string, string>;
    missingRequired: string[];
  }[];
};

test('compiled prompts match the /tmp oracle', () => {
  for (const row of fixtures.cases) {
    const config = mergeConfig(row.config);
    assert.equal(compilePrompt(config, row.title, row.body, row.context, row.identities), row.prompt, row.name);
    assert.deepEqual(summaries(config), row.summaries, `${row.name} summaries`);
    assert.deepEqual(missingRequired(config, {}, catalogFor(row.identities)), row.missingRequired, `${row.name} missing`);
  }
});

test('prompt notes keep title, instructions, and context', () => {
  const body = promptNoteBody('Harbor', 'Build a notes inbox.', [{ kind: 'link', value: 'https://example.com' }]);
  assert.deepEqual(readPromptNote({ title: 'Harbor', body }), {
    title: 'Harbor',
    instructions: 'Build a notes inbox.',
    context: [{ kind: 'link', value: 'https://example.com' }],
  });
});

test('old ship targets migrate to clients and a server', () => {
  const local = mergeConfig({ target: { kind: 'local' }, ui: { surfaces: ['web'] }, stack: { backend: 'python', frontend: 'none' } });
  assert.deepEqual(local.ship, { clients: ['local_web'], server: 'local' });
  assert.equal((local.stack as { match_intent: boolean }).match_intent, false);
  const vercel = mergeConfig({ target: { kind: 'vercel' }, ui: { surfaces: ['web'] } });
  assert.deepEqual(vercel.ship, { clients: ['vercel_web'], server: 'vercel' });
  const store = mergeConfig({ target: { kind: 'app_store', app_store: { platform: 'universal' } }, stack: { backend: 'none' } });
  assert.deepEqual(store.ship, { clients: ['ios', 'macos'], server: 'none' });
  const aws = mergeConfig({ target: { kind: 'aws' }, ui: { surfaces: ['web', 'macos'] } });
  assert.deepEqual(aws.ship, { clients: ['local_web', 'macos'], server: 'aws' });
});

test('macOS stays Swift alone and becomes Tauri with Windows or Linux', () => {
  const alone = mergeConfig({ ship: { clients: ['macos'], server: 'none' }, stack: { match_intent: true } });
  assert.match(compilePrompt(alone, 'Harbor', 'Ship the Mac app.'), /native SwiftUI Mac app/);
  const mixed = mergeConfig({ ship: { clients: ['macos', 'windows', 'debian'], server: 'none' }, stack: { match_intent: true } });
  const prompt = compilePrompt(mixed, 'Harbor', 'Ship the desktop apps.');
  assert.match(prompt, /Tauri desktop app that wraps the web UI and package it for macOS/);
  assert.match(prompt, /Desktop clients share one Tauri app/);
});

test('macOS can be notarized while iOS goes through the App Store', () => {
  const config = mergeConfig({
    ship: { clients: ['macos', 'ios'], server: 'none' },
    stack: { match_intent: true },
    target: { app_store: { macos_distribution: 'direct_notarized', bundle_id: 'com.example.app', team_id: 'TEAMID1234' } },
  });
  const prompt = compilePrompt(config, 'Harbor', 'Ship Mac and iPhone.');
  assert.match(prompt, /macOS distribution: Developer ID sign and notarize/);
  assert.match(prompt, /App Store: ship iOS through TestFlight, then the App Store/);
});

test('prompt notes keep folder context', () => {
  const body = promptNoteBody('Harbor', 'Build a notes inbox.', [{ kind: 'folder', value: 'docs' }]);
  assert.deepEqual(readPromptNote({ title: 'Harbor', body }), {
    title: 'Harbor',
    instructions: 'Build a notes inbox.',
    context: [{ kind: 'folder', value: 'docs' }],
  });
});
