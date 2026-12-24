import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { deflateRawSync, gzipSync } from 'node:zlib';
import { collectImport } from '../src/importer.ts';
import { blankRecipe, createdParts, createdTime, isRecipesFolder, parsePaprika, photoLine, readPaprikaMarker, readPaprikaRecipe, recipeMarkdown, recipePhoto, recipePhotoTarget } from '../src/recipes.ts';

type Paprika = {
  recipes: { case: string; json: Record<string, unknown>; photo: { source: string; name?: string; url?: string } | null; photoTarget: string | null; created: number[] | null; markdown: string }[];
  gzip: { base64: string; markdown: string };
  markers: { body: string; uid: string | null; hash: string | null }[];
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

test('a recipe note remembers its Paprika uid and hash, and its card finds the photo', () => {
  for (const row of fixtures.markers) {
    const marker = readPaprikaMarker(row.body);
    assert.deepEqual(marker ?? null, row.uid === null ? null : { uid: row.uid, hash: row.hash }, row.body);
  }
  assert.equal(recipePhotoTarget(fixtures.recipes[0].markdown), fixtures.recipes[0].photoTarget);
  assert.equal(recipePhotoTarget('# Chowder\n'), undefined);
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
  const result = await collectImport([{ path: 'My Recipes.paprikarecipes', modified: 9, read: async () => archive }], { recipes: 'Recipes 2' });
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
  const result = await collectImport([{ path: 'Gumbo.paprikarecipe', modified: 1, read: async () => Uint8Array.from(Buffer.from(JSON.stringify(big))) }]);
  assert.equal(result.notes[0].folder, 'Recipes');
  assert.match(result.notes[0].body, /!\[photo\]\(data:image\/jpeg;base64,dGh1bWI=\)/);
  assert.equal(result.images, 1);
});
