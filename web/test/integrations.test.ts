import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { addsOnWeb, allowsMultiple, clearAddRequest, integrationCatalog, takeAddRequest, unavailableHere } from '../src/integrations.ts';
import { homeBubbles, integrationSummaries } from '../src/welcome.ts';

const shared = JSON.parse(readFileSync(new URL('../../shared/integrations.json', import.meta.url), 'utf8')) as { integrations: typeof integrationCatalog };

test('the marketplace lists the same integrations on the web, Mac, and iPhone', () => {
  assert.deepEqual(integrationCatalog, shared.integrations);
  const swift = readFileSync(new URL('../../Dear/Integrations/Integrations.swift', import.meta.url), 'utf8');
  for (const entry of shared.integrations) {
    assert.ok(swift.includes(`case .${entry.kind}: "${entry.name}"`), `Swift title for ${entry.kind}`);
    assert.ok(swift.includes(`"${entry.tagline}"`), `Swift tagline for ${entry.kind}`);
    assert.ok(integrationSummaries[entry.id], `web summary for ${entry.id}`);
    assert.ok(homeBubbles.some(bubble => bubble.id === entry.id), `web add dialog for ${entry.id}`);
  }
  assert.deepEqual(integrationCatalog.filter(addsOnWeb).map(entry => entry.id), ['kanban', 'mindmap', 'house', 'countdown', 'gifts', 'accounts', 'topten', 'github', 'gitlab', 'readwise', 'songs', 'lightr', 'inspiration', 'prompts', 'recipes', 'raindrop', 'skills']);
  assert.equal(allowsMultiple('kanban'), true);
  assert.equal(allowsMultiple('songs'), false);
  assert.equal(unavailableHere(integrationCatalog.find(entry => entry.id === 'vault')!), 'Add it on the Mac or iPhone.');
  assert.equal(unavailableHere(integrationCatalog.find(entry => entry.id === 'dev')!), 'Add it in the Mac app.');
});

test('an add request from the marketplace survives the sign-in and is cleared once used', () => {
  const jar = new Map<string, string>();
  const storage = { getItem: (key: string) => jar.get(key) ?? null, setItem: (key: string, value: string) => { jar.set(key, value); }, removeItem: (key: string) => { jar.delete(key); } };
  assert.equal(takeAddRequest('?add=kanban', storage), 'kanban');
  assert.equal(takeAddRequest('', storage), 'kanban', 'after the sign-in reload');
  clearAddRequest(storage);
  assert.equal(takeAddRequest('', storage), undefined);
  assert.equal(takeAddRequest('?add=notreal', storage), undefined);
});
