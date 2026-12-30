import assert from 'node:assert/strict';
import test from 'node:test';
import { encodeAICredentialBook, parseAICredentialBook, saveAIKey, savedAIKey } from '../src/aiCredentials.ts';
import { mergeAICredentialBooks } from '../src/aiCredentialSync.ts';
import { apiOptions, splitModelID, withSelectedOption } from '../src/promptAI.ts';

test('AI credential books round-trip and reject a key with a space', () => {
  const book = { openai: { token: 'sk-test', modified: 5 } };
  assert.deepEqual(parseAICredentialBook(encodeAICredentialBook(book)), book);
  assert.throws(() => parseAICredentialBook('{"openai":{"token":"has space","modified":1}}'));
});

test('a newer remote AI key replaces the browser copy', () => {
  const merged = mergeAICredentialBooks(
    { openai: { token: 'sk-old', modified: 1 } },
    { openai: { token: 'sk-new', modified: 9 } },
    10,
    false,
  );
  assert.equal(merged.book.openai?.token, 'sk-new');
  assert.equal(merged.writeLocal, true);
});

test('the model dropdown lists only providers with a saved key', () => {
  const options = apiOptions({ openai: 'sk-test' }, { openai: ['gpt-5.5'] });
  assert.deepEqual(options.map(option => option.id), ['openai:gpt-5.5']);
  assert.equal(options[0]?.label, 'OpenAI · gpt-5.5');
  assert.equal(splitModelID('anthropic:claude-sonnet-4-5').route, 'anthropic');
  assert.equal(splitModelID('gpt-5.5').route, 'cursor');
});

test('the Cursor dropdown lists every returned model and keeps the current choice', () => {
  const ids = Array.from({ length: 15 }, (_, index) => `model-${index + 1}`);
  const options = apiOptions({ cursor: 'crsr-test' }, { cursor: ids });
  assert.equal(options.length, 15);
  assert.equal(options[0]?.id, 'cursor:model-1');
  const kept = withSelectedOption(options, 'cursor:composer-2.5');
  assert.equal(kept.at(-1)?.id, 'cursor:composer-2.5');
});

test('saving and revoking a key stays in this browser copy', () => {
  const jar = {
    store: new Map<string, string>(),
    getItem(key: string) { return this.store.get(key) ?? null; },
    setItem(key: string, value: string) { this.store.set(key, value); },
  };
  saveAIKey('openai', ' sk-test ', 3, jar);
  assert.equal(savedAIKey('openai', jar), 'sk-test');
  saveAIKey('openai', '', 4, jar);
  assert.equal(savedAIKey('openai', jar), '');
});
