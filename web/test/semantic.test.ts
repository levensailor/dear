import assert from 'node:assert/strict';
import test from 'node:test';
import { noteFromFields, type Note } from '../src/library.ts';
import {
  DUPLICATE_THRESHOLD,
  RELATED_THRESHOLD,
  SEARCH_THRESHOLD,
  SemanticIndex,
  contentHash,
  cosineSimilarity,
  extractSemanticText,
  isSemanticEligible,
  memorySemanticStorage,
  type Embedder,
} from '../src/semantic.ts';

function makeNote(id: string, path: string, body: string, kind?: string): Note {
  const note = noteFromFields(id, path, body, Date.now(), false);
  return kind ? { ...note, kind } : note;
}

/** Deterministic local bag-of-keywords embedder for unit tests (zero network). */
function keywordEmbedder(vocab: string[]): Embedder {
  return {
    modelId: 'test-local-v1',
    async embed(text: string): Promise<number[]> {
      const lower = text.toLowerCase();
      return vocab.map(word => (lower.includes(word) ? 1 : 0));
    },
  };
}

test('isSemanticEligible skips _Trash and notes kept out of All Notes', () => {
  assert.equal(isSemanticEligible(makeNote('1', 'Work/Plan.md', '# Plan\n\nShip semantic search')), true);
  assert.equal(isSemanticEligible(makeNote('2', '_Trash/Old.md', '# Old\n\nDeleted note')), false);
  assert.equal(isSemanticEligible(makeNote('3', 'Songs/Setlist.md', '# Setlist\n\nVerse 1')), false);
  assert.equal(isSemanticEligible(makeNote('4', 'Lightr/Wrap.md', '# Wrap\n\nVinyl')), false);
  assert.equal(isSemanticEligible(makeNote('5', 'Inspiration/Globe.md', '# Globe\n\nIdeas')), false);
  assert.equal(isSemanticEligible(makeNote('6', 'House/Chores.md', '# Chores\n\nFilter')), false);
  assert.equal(isSemanticEligible(makeNote('7', 'Board/Kanban.md', '# Board\n<!-- dear-kanban {} -->')), false);
  assert.equal(isSemanticEligible(makeNote('8', 'Map/Mind.md', '# Map\n<!-- dear-mindmap {} -->')), false);
  assert.equal(isSemanticEligible(makeNote('9', 'Work/Kanban.md', '# Board\n\nBody', 'kanban')), false);
  assert.equal(isSemanticEligible(makeNote('10', 'Work/Map.md', '# Map\n\nBody', 'mindmap')), false);
});

test('extractSemanticText strips front matter and inline image data', () => {
  const note = makeNote('1', 'Notes/Photo.md', '---\ntags: [a]\n---\n# Trip\n\n![beach](data:image/png;base64,AAAA) Sunny day');
  const text = extractSemanticText(note);
  assert.ok(text.includes('Trip'));
  assert.ok(text.includes('Sunny day'));
  assert.ok(!text.includes('base64'));
  assert.ok(!text.includes('tags:'));
});

test('SemanticIndex ranks meaning search, related notes, and duplicate hints', async () => {
  const vocab = ['coffee', 'espresso', 'roast', 'guitar', 'chords', 'budget', 'taxes'];
  const embedder = keywordEmbedder(vocab);
  const index = new SemanticIndex(memorySemanticStorage());

  const notes = [
    makeNote('n1', 'Notes/Coffee.md', '# Coffee Guide\n\nDialing in espresso roast'),
    makeNote('n2', 'Notes/CoffeeDup.md', '# Coffee Guide Copy\n\nDialing in espresso roast'),
    makeNote('n3', 'Notes/Cafe.md', '# Cafe Notes\n\nGreat espresso and coffee'),
    makeNote('n4', 'Notes/Music.md', '# Practice\n\nAcoustic guitar chords'),
    makeNote('n5', '_Trash/CoffeeTrash.md', '# Trash Coffee\n\nDialing in espresso roast'),
  ];

  const stats = await index.reconcile(notes, embedder);
  assert.equal(stats.indexed, 4);
  assert.equal(index.size, 4);

  const qVec = await embedder.embed('espresso coffee');
  const hits = index.search(qVec, notes, SEARCH_THRESHOLD);
  assert.equal(hits.length, 3);
  assert.ok(hits.every(h => h.note.id !== 'n4' && h.note.id !== 'n5'));

  const related = index.relatedNotes('n1', notes, 5, RELATED_THRESHOLD);
  assert.deepEqual(related.map(r => r.note.id), ['n2', 'n3']);

  const dups = index.duplicateHints('n1', notes, DUPLICATE_THRESHOLD);
  assert.deepEqual(dups.map(d => d.note.id), ['n2']);
});

test('SemanticIndex invalidates on edit and prunes deleted or trashed notes', async () => {
  const vocab = ['alpha', 'beta'];
  const embedder = keywordEmbedder(vocab);
  const index = new SemanticIndex(memorySemanticStorage());

  const v1 = makeNote('n1', 'Notes/A.md', '# A\n\nalpha');
  await index.reconcile([v1], embedder);
  const hash1 = index.getEntry('n1')?.hash;
  assert.equal(hash1, contentHash(extractSemanticText(v1)));

  // Unchanged note is not re-embedded.
  const noop = await index.reconcile([v1], embedder);
  assert.equal(noop.indexed, 0);

  // Edited note is re-embedded.
  const v2 = makeNote('n1', 'Notes/A.md', '# A\n\nbeta');
  const edited = await index.reconcile([v2], embedder);
  assert.equal(edited.indexed, 1);
  assert.notEqual(index.getEntry('n1')?.hash, hash1);

  // Trashed note is pruned.
  const trashed = makeNote('n1', '_Trash/A.md', '# A\n\nbeta');
  const pruned = await index.reconcile([trashed], embedder);
  assert.equal(pruned.removed, 1);
  assert.equal(index.size, 0);
});

test('No embedding or note text leaves the device during indexing or search', async () => {
  const originalFetch = globalThis.fetch;
  const networkCalls: string[] = [];
  globalThis.fetch = (async (input: RequestInfo | URL) => {
    networkCalls.push(String(input));
    throw new Error('Unexpected network request from semantic search');
  }) as typeof fetch;

  try {
    const vocab = ['secret', 'private', 'local'];
    const embedder = keywordEmbedder(vocab);
    const index = new SemanticIndex(memorySemanticStorage());
    const notes = [
      makeNote('s1', 'Notes/Private.md', '# Private\n\nsecret local note'),
      makeNote('s2', 'Notes/Private2.md', '# Private 2\n\nsecret local note'),
    ];
    await index.reconcile(notes, embedder);
    const q = await embedder.embed('secret local');
    index.search(q, notes);
    index.relatedNotes('s1', notes);
    index.duplicateHints('s1', notes);
    assert.equal(networkCalls.length, 0);
    assert.ok(cosineSimilarity([1, 0], [1, 0]) > 0.99);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
