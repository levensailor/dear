import assert from 'node:assert/strict';
import test from 'node:test';
import { clearOpenRequest, findLinkedNote, takeOpenRequest } from '../src/deepLink.ts';

const id = '6F1C2D3E-4F50-4617-8899-AABBCCDDEEFF';
const jar = () => {
  const items = new Map<string, string>();
  return { getItem: (key: string) => items.get(key) ?? null, setItem: (key: string, value: string) => { items.set(key, value); }, removeItem: (key: string) => { items.delete(key); } };
};

test('an open link survives the sign-in and is cleared once used', () => {
  const storage = jar();
  assert.equal(takeOpenRequest(`?open=${id}`, storage), id);
  assert.equal(takeOpenRequest('', storage), id, 'after the sign-in reload');
  clearOpenRequest(storage);
  assert.equal(takeOpenRequest('', storage), undefined);
});

test('an open link must carry a note id', () => {
  const storage = jar();
  assert.equal(takeOpenRequest(`?open=${id}`, storage), id);
  assert.equal(takeOpenRequest('?open=javascript:alert(1)', storage), undefined);
  assert.equal(takeOpenRequest('', storage), undefined, 'a bad link clears the older request');
  assert.equal(takeOpenRequest('?open=', storage), undefined);
  assert.equal(takeOpenRequest(`?open=${id}x`, storage), undefined);
  assert.equal(takeOpenRequest(`?open=%20${id.toLowerCase()}%20`, storage), id.toLowerCase());
});

test('an open link finds the note whatever the case of its id', () => {
  assert.equal(findLinkedNote(['A', id], id.toLowerCase()), id);
  assert.equal(findLinkedNote([id.toLowerCase()], id), id.toLowerCase());
  assert.equal(findLinkedNote(['A'], id), undefined);
});

test('storage that throws keeps the request for this load only', () => {
  const broken = { getItem: () => { throw new Error('blocked'); }, setItem: () => { throw new Error('blocked'); }, removeItem: () => { throw new Error('blocked'); } };
  assert.equal(takeOpenRequest(`?open=${id}`, broken), id);
  assert.equal(takeOpenRequest('', broken), undefined);
  clearOpenRequest(broken);
});
