import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { deflateRawSync, gzipSync } from 'node:zlib';
import { collectImport, collectPaprika } from '../src/importer.ts';
import { namedNoteID } from '../src/kanban/model.ts';
import {
  blankRecipe, commonsPhoto, commonsURL, createdParts, createdTime, findPlaceholder, hasRealPhoto, isRecipeStore, isRecipesFolder, migrateRecipeMarkers,
  openversePhoto, openverseURL, parsePaprika, photoLine, placeholderLine, placeholderLookups, readPaprikaMarker, readPaprikaRecipe, readRecipeStore,
  recipeImportAction, recipeMarkdown, recipePhoto, recipePhotoTarget, recipeSourceURL, recipeStoreBody, recipeStoreID, searchTitle, stripPaprikaMarker,
  withoutPlaceholder, withPlaceholder, type PlaceholderPhoto, type RecipeStoreEntry,
} from '../src/recipes.ts';

type Paprika = {
  recipes: { case: string; json: Record<string, unknown>; photo: { source: string; name?: string; url?: string } | null; photoTarget: string | null; created: number[] | null; markdown: string }[];
  gzip: { base64: string; markdown: string };
  markers: { body: string; uid: string | null; hash: string | null }[];
  strip: { body: string; stripped: string }[];
  store: { entries: RecipeStoreEntry[]; body: string; empty: string };
  migrate: { entries: RecipeStoreEntry[]; notes: { id: string; body: string }[]; changed: { id: string; body: string }[] };
  importActions: { case: string; entry: RecipeStoreEntry | null; hash: string; exists: boolean; action: string }[];
  placeholder: {
    photo: PlaceholderPhoto; line: string;
    with: { body: string; result: string }[];
    without: { body: string; result: string; target: string }[];
    source: { body: string; url: string | null }[];
    search: { title: string; openverse: string; commons: string; skipped: string[] };
    openverse: { response: unknown; photo: PlaceholderPhoto; empty: unknown };
    commons: { response: unknown; photo: PlaceholderPhoto; empty: unknown };
  };
};

const fixtures = (JSON.parse(readFileSync(new URL('../../shared/import-fixtures.json', import.meta.url), 'utf8')) as { paprika: Paprika }).paprika;

test('Paprika recipes become the same Markdown as on the Mac and iPhone', () => {
  for (const row of fixtures.recipes) {
    const recipe = parsePaprika(row.json);
    assert.ok(recipe, row.case);
    const choice = recipePhoto(recipe);
    const shown = choice && (choice.source === 'url' ? { source: choice.source, url: choice.url } : { source: choice.source, name: choice.name });
    assert.deepEqual(shown ?? null, row.photo, `${row.case} photo`);
    assert.equal(recipeMarkdown(recipe, row.photoTarget ? photoLine(row.photoTarget) : undefined), row.markdown, row.case);
    assert.deepEqual(createdParts(recipe.created) ?? null, row.created, `${row.case} created`);
  }
});

test('recipe notes carry no Paprika marker, and an earlier one still reads and strips', () => {
  for (const row of fixtures.recipes) assert.doesNotMatch(row.markdown, /paprika:/, row.case);
  for (const row of fixtures.markers) {
    const marker = readPaprikaMarker(row.body);
    assert.deepEqual(marker ?? null, row.uid === null ? null : { uid: row.uid, hash: row.hash }, row.body);
  }
  for (const row of fixtures.strip) assert.equal(stripPaprikaMarker(row.body), row.stripped, row.body);
  assert.equal(recipePhotoTarget(fixtures.recipes[0].markdown), fixtures.recipes[0].photoTarget);
  assert.equal(recipePhotoTarget('# Chowder\n'), undefined);
});

test('_recipes.md keeps each recipe uid, hash, note, and photo check, one id per folder', async () => {
  const { store } = fixtures;
  assert.equal(recipeStoreBody(store.entries), store.body);
  assert.equal(recipeStoreBody([...store.entries].reverse()), store.body);
  assert.deepEqual(readRecipeStore(store.body), store.entries);
  assert.equal(recipeStoreBody([]), store.empty);
  assert.deepEqual(readRecipeStore(store.empty), []);
  assert.equal(isRecipeStore({ path: 'Recipes/_recipes.md', body: '' }), true);
  assert.equal(isRecipeStore({ path: 'Recipes/Moved.md', body: store.body }), true);
  assert.equal(isRecipeStore({ path: 'Recipes/Gumbo.md', body: '# Gumbo\n' }), false);
  assert.equal(await recipeStoreID('Recipes/Dinner'), await recipeStoreID('Recipes'));
  assert.equal(await recipeStoreID('Recipes'), await namedNoteID('recipes', 'Recipes'));
});

test('markers in existing recipe notes move into the store and come off the notes', () => {
  const { migrate, store } = fixtures;
  const result = migrateRecipeMarkers(migrate.notes, migrate.entries);
  assert.equal(recipeStoreBody(result.entries), store.body);
  assert.deepEqual(result.changed.map(item => ({ id: item.id.toUpperCase(), body: item.body })), migrate.changed);
  for (const item of result.changed) assert.equal(readPaprikaMarker(item.body), undefined);
  assert.deepEqual(migrateRecipeMarkers(result.changed, result.entries).changed, []);
});

test('a re-import adds new recipes, skips unchanged ones, and rewrites changed ones', () => {
  for (const row of fixtures.importActions) {
    assert.equal(recipeImportAction(row.entry ?? undefined, row.hash, () => row.exists), row.action, row.case);
  }
});

test('a placeholder photo is marked, credited, and gives way to a real photo', () => {
  const { placeholder } = fixtures;
  assert.equal(placeholderLine(placeholder.photo), placeholder.line);
  for (const row of placeholder.with) assert.equal(withPlaceholder(row.body, placeholder.photo), row.result, row.body);
  for (const row of placeholder.without) {
    assert.equal(withoutPlaceholder(row.body), row.result, row.body);
    assert.equal(recipePhotoTarget(row.body), row.target, row.body);
  }
  assert.equal(hasRealPhoto(placeholder.with[0].result), false);
  assert.equal(hasRealPhoto(placeholder.with[2].result), true);
  for (const row of placeholder.source) assert.equal(recipeSourceURL(row.body) ?? null, row.url, row.body);
  assert.equal(openverseURL(placeholder.search.title), placeholder.search.openverse);
  assert.equal(commonsURL(placeholder.search.title), placeholder.search.commons);
  for (const title of placeholder.search.skipped) assert.equal(searchTitle(title), '', title);
  assert.deepEqual(openversePhoto(placeholder.openverse.response), placeholder.openverse.photo);
  assert.equal(openversePhoto(placeholder.openverse.empty), undefined);
  assert.deepEqual(commonsPhoto(placeholder.commons.response), placeholder.commons.photo);
  assert.equal(commonsPhoto(placeholder.commons.empty), undefined);
});

test('a placeholder is looked for on the recipe page, then Openverse, then Wikimedia Commons', async () => {
  const { placeholder } = fixtures;
  const page = { url: 'data:image/jpeg;base64,aGVsbG8=', credit: 'From example.com' };
  const calls: string[] = [];
  const sources = (answers: { page?: PlaceholderPhoto; openverse?: unknown; commons?: unknown; fail?: string[] }) => ({
    pagePhoto: async (url: string) => { calls.push(`page ${url}`); if (answers.fail?.includes('page')) throw new Error('page'); return answers.page; },
    getJSON: async (url: string) => {
      const name = url.includes('openverse') ? 'openverse' : 'commons';
      calls.push(name);
      if (answers.fail?.includes(name)) throw new Error(name);
      return name === 'openverse' ? answers.openverse : answers.commons;
    },
  });
  const title = placeholder.search.title;
  const source = 'https://example.com/gumbo';

  assert.deepEqual(await findPlaceholder(placeholderLookups(title, source, sources({ page, openverse: placeholder.openverse.response }))), { state: 'found', photo: page });
  assert.deepEqual(calls, [`page ${source}`]);

  calls.length = 0;
  assert.deepEqual(await findPlaceholder(placeholderLookups(title, source, sources({ openverse: placeholder.openverse.response }))), { state: 'found', photo: placeholder.openverse.photo });
  assert.deepEqual(calls, [`page ${source}`, 'openverse']);

  calls.length = 0;
  const commons = await findPlaceholder(placeholderLookups(title, undefined, sources({ fail: ['openverse'], commons: placeholder.commons.response })));
  assert.deepEqual(commons, { state: 'found', photo: placeholder.commons.photo });
  assert.deepEqual(calls, ['openverse', 'commons']);

  assert.deepEqual(await findPlaceholder(placeholderLookups(title, source, sources({ openverse: placeholder.openverse.empty, commons: placeholder.commons.empty }))), { state: 'none' });
  assert.deepEqual(await findPlaceholder(placeholderLookups(title, source, sources({ fail: ['page', 'openverse', 'commons'] }))), { state: 'failed' });
  assert.deepEqual(await findPlaceholder(placeholderLookups('New recipe', undefined, sources({}))), { state: 'none' });
});

test('a .paprikarecipe reads as gzip JSON or plain JSON', async () => {
  const gz = Uint8Array.from(Buffer.from(fixtures.gzip.base64, 'base64'));
  const zipped = await readPaprikaRecipe(gz);
  assert.ok(zipped);
  assert.equal(recipeMarkdown(zipped), fixtures.gzip.markdown);
  const plain = await readPaprikaRecipe(Uint8Array.from(Buffer.from(JSON.stringify({ uid: 'GZ-1', hash: 'abc', name: 'Tiny' }))));
  assert.equal(plain && recipeMarkdown(plain), fixtures.gzip.markdown);
  assert.equal(await readPaprikaRecipe(Uint8Array.from(Buffer.from('not json'))), undefined);
});

test('the Recipes folder is a card board only once the integration owns it', () => {
  assert.equal(isRecipesFolder('Recipes', []), false);
  assert.equal(isRecipesFolder('Recipes', ['Recipes']), true);
  assert.equal(isRecipesFolder('Recipes/Dinner', ['Recipes']), true);
  assert.equal(isRecipesFolder('Recipes Old', ['Recipes Old']), false);
  assert.equal(blankRecipe('Soup'), '# Soup\n\n## Ingredients\n- \n\n## Instructions\n1. \n');
});

function zip(files: Record<string, Uint8Array>): Uint8Array<ArrayBuffer> {
  const parts: Buffer[] = [];
  const central: Buffer[] = [];
  let offset = 0;
  for (const [name, content] of Object.entries(files)) {
    const data = Buffer.from(content);
    const packed = deflateRawSync(data);
    const label = Buffer.from(name);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(8, 8);
    local.writeUInt32LE(packed.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(label.length, 26);
    parts.push(local, label, packed);
    const entry = Buffer.alloc(46);
    entry.writeUInt32LE(0x02014b50, 0);
    entry.writeUInt16LE(8, 10);
    entry.writeUInt32LE(packed.length, 20);
    entry.writeUInt32LE(data.length, 24);
    entry.writeUInt16LE(label.length, 28);
    entry.writeUInt32LE(offset, 42);
    central.push(entry, label);
    offset += 30 + label.length + packed.length;
  }
  const directory = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(Object.keys(files).length, 8);
  end.writeUInt16LE(Object.keys(files).length, 10);
  end.writeUInt32LE(directory.length, 12);
  end.writeUInt32LE(offset, 16);
  return Uint8Array.from(Buffer.concat([...parts, directory, end]));
}

const entry = (row: Paprika['recipes'][number]) => Uint8Array.from(gzipSync(Buffer.from(JSON.stringify(row.json))));

test('a .paprikarecipes export imports one note per recipe into the Recipes folder', async () => {
  const [gumbo, chowder, cheesecake] = fixtures.recipes;
  const archive = zip({
    'Chicken Sausage Gumbo.paprikarecipe': entry(gumbo),
    'Chowder.paprikarecipe': entry(chowder),
    'Sous Vide Cheesecake with Blueberry Compote.paprikarecipe': entry(cheesecake),
  });
  const result = await collectPaprika([{ path: 'My Recipes.paprikarecipes', modified: 9, read: async () => archive }], { recipes: 'Recipes 2' });
  assert.equal(result.notes.length, 3);
  assert.equal(result.images, 2);
  assert.equal(result.left, 0);
  const byTitle = new Map(result.notes.map(note => [note.body.split('\n')[0], note]));
  const soup = byTitle.get('# Chowder');
  assert.deepEqual(soup, { folder: 'Recipes 2', body: chowder.markdown, modified: createdTime('2023-09-19 23:10:47'), recipe: { uid: '3DF8EDE5-5CB8-4808-87A4-03556AB5A035', hash: 'D2FE66C3245883A8D148B9EBF755BF107F15E9EB3AEC032DA9F3A3B6897D5624' } });
  assert.equal(createdTime('2023-09-19 23:10:47'), new Date(2023, 8, 19, 23, 10, 47).getTime());
  const stew = byTitle.get('# Chicken Sausage Gumbo');
  assert.ok(stew);
  assert.equal(stew.body, gumbo.markdown.replace(`(${gumbo.photoTarget})`, '(data:image/jpeg;base64,aGVsbG8=)'));
});

test('a recipe photo too large for a web note falls back to the thumbnail', async () => {
  const [gumbo] = fixtures.recipes;
  const big = { ...gumbo.json, photos: [{ name: '1', filename: '06BA257E-3688-429C-821D-48E843100178.jpg', data: 'A'.repeat(800_000) }] };
  const result = await collectPaprika([{ path: 'Gumbo.paprikarecipe', modified: 1, read: async () => Uint8Array.from(Buffer.from(JSON.stringify(big))) }]);
  assert.equal(result.notes[0].folder, 'Recipes');
  assert.match(result.notes[0].body, /!\[photo\]\(data:image\/jpeg;base64,dGh1bWI=\)/);
  assert.equal(result.images, 1);
});

test('Import Notes leaves Paprika exports to the Recipes board and counts them', async () => {
  const [gumbo, chowder] = fixtures.recipes;
  const archive = zip({ 'Chowder.paprikarecipe': entry(chowder) });
  const result = await collectImport([
    { path: 'My Recipes.paprikarecipes', modified: 9, read: async () => archive },
    { path: 'Gumbo.paprikarecipe', modified: 1, read: async () => entry(gumbo) },
    { path: 'Note.md', modified: 2, read: async () => Uint8Array.from(Buffer.from('# Note\n\nHi\n')) },
  ]);
  assert.deepEqual(result.notes.map(note => note.body), ['# Note\n\nHi\n']);
  assert.equal(result.recipes, 2);
});
