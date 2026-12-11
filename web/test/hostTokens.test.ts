import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { hasHostToken, repoRequestHeaders, saveHostToken, tokenForURL } from '../src/hostTokens.ts';

test('host tokens stay in this browser and match the Mac request headers', () => {
  const bag = new Map<string, string>();
  const previous = globalThis.localStorage;
  globalThis.localStorage = {
    getItem: key => bag.get(key) ?? null,
    setItem: (key, value) => { bag.set(key, value); },
    removeItem: key => { bag.delete(key); },
    clear: () => bag.clear(),
    key: () => null,
    get length() { return bag.size; },
  } as Storage;
  try {
    saveHostToken('github', ' ghp_example ');
    saveHostToken('gitlab', 'glpat-example', 'gitlab.com');
    saveHostToken('gitlab', 'self-example', 'https://git.example.com/');
    assert.equal(tokenForURL('https://api.github.com/repos/a/b'), 'ghp_example');
    assert.equal(tokenForURL('https://gitlab.com/api/v4/user'), 'glpat-example');
    assert.equal(tokenForURL('https://git.example.com/api/v4/projects/1'), 'self-example');
    assert.equal(tokenForURL('https://gitlab.com/levensailor/dialops'), '');

    const github = repoRequestHeaders('https://api.github.com/user');
    assert.equal(github.Authorization, 'Bearer ghp_example');
    assert.equal(github['X-GitHub-Api-Version'], '2022-11-28');
    assert.equal(github.Accept, 'application/vnd.github+json');
    assert.equal(github['PRIVATE-TOKEN'], undefined);

    const gitlab = repoRequestHeaders('https://gitlab.com/api/v4/projects/group%2Fname');
    assert.equal(gitlab['PRIVATE-TOKEN'], 'glpat-example');
    assert.equal(gitlab.Authorization, undefined);

    const raw = repoRequestHeaders('https://api.github.com/repos/a/b/readme', { Accept: 'application/vnd.github.raw' });
    assert.equal(raw.Accept, 'application/vnd.github.raw');
    assert.equal(raw.Authorization, 'Bearer ghp_example');

    saveHostToken('github', '');
    assert.equal(hasHostToken('github'), false);
    assert.equal(repoRequestHeaders('https://api.github.com/user').Authorization, undefined);
    assert.equal(hasHostToken('gitlab', 'https://gitlab.com'), true);
    assert.equal(repoRequestHeaders('https://gitlab.example.com/api/v4/user')['PRIVATE-TOKEN'], undefined);
  } finally {
    if (previous) globalThis.localStorage = previous;
    else delete (globalThis as { localStorage?: Storage }).localStorage;
  }
});

test('the site can call any saved https GitLab host', () => {
  const headers = JSON.parse(readFileSync(new URL('../vercel.json', import.meta.url), 'utf8')).headers[0].headers as { key: string; value: string }[];
  const policy = headers.find(header => header.key === 'Content-Security-Policy')?.value ?? '';
  const directive = (name: string) => policy.split(';').map(part => part.trim()).find(part => part.startsWith(`${name} `)) ?? '';
  assert.match(directive('connect-src'), /(^|\s)https:(\s|$)/);
  assert.match(directive('img-src'), /(^|\s)https:(\s|$)/);
  assert.doesNotMatch(directive('script-src'), /(^|\s)https:(\s|$)/);
});
