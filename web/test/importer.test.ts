import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { deflateRawSync } from 'node:zlib';
import { cleanName, collectImport, enexDate, enmlToMarkdown, importFolder, md5, noteLinks, parseEnex, resolveAttachment, rewriteEmbeds, skipPath, tagLine, titled, type ImportFile } from '../src/importer.ts';

type Fixtures = {
  names: { file: string; name: string }[];
  folders: { path: string; folder: string }[];
  skips: { path: string; skip: boolean }[];
  titles: { name: string; text: string; body: string }[];
  embeds: { body: string; dir: string; out: string }[];
  embedFiles: string[];
  links: { body: string; out: string }[];
  tags: { tags: string[]; line: string }[];
  dates: { value: string; ms: number | null }[];
  enml: { enml: string; markdown: string }[];
  enex: { xml: string; notes: { title: string; created: number | null; updated: number | null; tags: string[]; content: string; resources: { mime: string; name: string; data: string }[] }[] };
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/import-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

test('file and folder names match the Mac and iPhone import', () => {
  for (const row of fixtures.names) assert.equal(cleanName(row.file), row.name, row.file);
  for (const row of fixtures.folders) assert.equal(importFolder(row.path), row.folder, row.path);
  for (const row of fixtures.skips) assert.equal(skipPath(row.path), row.skip, row.path);
});

test('an imported note shows its file name as the title unless it starts with a heading', () => {
  for (const row of fixtures.titles) assert.equal(titled(row.name, row.text), row.body, JSON.stringify(row.text));
});

test('picture embeds and links between pages read the same as on the Mac and iPhone', () => {
  for (const row of fixtures.embeds) {
    const out = rewriteEmbeds(row.body, (alt, target) => {
      const path = resolveAttachment(target, row.dir, fixtures.embedFiles);
      return path ? `![${alt}](${path})` : undefined;
    });
    assert.equal(out, row.out, row.body);
  }
  for (const row of fixtures.links) assert.equal(noteLinks(row.body), row.out, row.body);
});

test('Evernote tags, dates, notes, and ENML convert the same as on the Mac and iPhone', () => {
  for (const row of fixtures.tags) assert.equal(tagLine(row.tags), row.line);
  for (const row of fixtures.dates) assert.equal(enexDate(row.value) ?? null, row.ms, row.value);
  for (const row of fixtures.enml) assert.equal(enmlToMarkdown(row.enml, hash => `![](${hash})`), row.markdown, row.enml);
  const notes = parseEnex(fixtures.enex.xml).map(note => ({ ...note, created: note.created ?? null, updated: note.updated ?? null }));
  assert.deepEqual(notes, fixtures.enex.notes);
});

test('md5 matches Node for the hashes Evernote uses to find attachments', () => {
  for (const text of ['', 'hello', 'a'.repeat(55), 'b'.repeat(56), 'c'.repeat(64), 'déjà vu '.repeat(40)]) {
    const bytes = new TextEncoder().encode(text);
    assert.equal(md5(bytes), createHash('md5').update(bytes).digest('hex'), text.slice(0, 20));
  }
});

const bytes = (content: string | Uint8Array) => typeof content === 'string' ? Buffer.from(content) : Buffer.from(content);

function zip(files: Record<string, string | Uint8Array>): Uint8Array<ArrayBuffer> {
  const parts: Buffer[] = [];
  const central: Buffer[] = [];
  let offset = 0;
  for (const [name, content] of Object.entries(files)) {
    const data = bytes(content);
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

const file = (path: string, content: string | Uint8Array, modified = 1_700_000_000_000): ImportFile => ({
  path, modified, read: async () => Uint8Array.from(bytes(content)),
});

const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47]);
const notion = '3f2a9c1e8b7d4a6f9e0c1b2a3d4e5f60';
const roadmap = '8a1b2c3d4e5f60718293a4b5c6d7e8f9';

test('a Notion export, Part ZIP included, becomes folders, wiki links, and pictures', async () => {
  const part = zip({
    [`Export/Projects ${notion}.md`]: `# Projects\n\nSee [Roadmap](Projects%20${notion}/Roadmap%20${roadmap}.md)\n`,
    [`Export/Projects ${notion}/Roadmap ${roadmap}.md`]: '# Roadmap\n\n![chart](chart.png)\n',
    [`Export/Projects ${notion}/chart.png`]: png,
    '__MACOSX/Export/._Projects.md': 'junk',
  });
  const result = await collectImport([{ path: 'Export-123.zip', modified: 5, read: async () => zip({ 'Part-1.zip': part }) }]);
  assert.deepEqual(result.notes, [
    { folder: 'Export', body: '# Projects\n\nSee [[Roadmap]]\n', modified: 5 },
    { folder: 'Export/Projects', body: '# Roadmap\n\n![chart](data:image/png;base64,iVBORw==)\n', modified: 5 },
  ]);
  assert.equal(result.images, 1);
});

test('an Obsidian vault folder keeps file names as titles and embeds its attachments', async () => {
  const result = await collectImport([
    file('Vault/Daily.md', 'Went out ![[photo.jpg]]\n', 7),
    file('Vault/Attachments/photo.jpg', png),
    file('Vault/.obsidian/app.json', '{}'),
    file('Vault/Empty.md', '  \n'),
  ]);
  assert.deepEqual(result.notes, [{ folder: 'Vault', body: '# Daily\n\nWent out ![Image](data:image/jpeg;base64,iVBORw==)\n', modified: 7 }]);
});

test('an Evernote notebook becomes a folder, with tags and pictures found by hash', async () => {
  const xml = '<en-export><note><title>Trip &amp; plans</title><content><![CDATA[<en-note><div>Pack</div><div><en-media type="image/png" hash="5d41402abc4b2a76b9719d911017c592"/></div></en-note>]]></content>'
    + '<updated>20260623T190504Z</updated><tag>travel</tag><tag>summer 2026</tag><resource><data encoding="base64">aGVsbG8=</data><mime>image/png</mime>'
    + '<resource-attributes><file-name>pic.png</file-name></resource-attributes></resource></note></en-export>';
  const result = await collectImport([file('Inbox.enex', xml)]);
  assert.deepEqual(result.notes, [{
    folder: 'Inbox',
    body: '# Trip & plans\n\nPack\n![pic.png](data:image/png;base64,aGVsbG8=)\n\n#travel #summer-2026\n',
    modified: 1782241504000,
  }]);
});

test('a notebook or folder named like an integration is not mistaken for one', async () => {
  const result = await collectImport([file('Songs.enex', '<note><title>Hymn</title><content><![CDATA[<en-note>La</en-note>]]></content></note>'), file('House/Chores.md', 'sweep')]);
  assert.deepEqual(result.notes.map(note => note.folder), ['Imported House', 'Imported Songs']);
});

test('an Apple Notes HTML export keeps folders, checklists, dates, tags, and images', async () => {
  const html = '<html><head><title>Lunch</title><meta name="modified" content="2026-06-23T19:05:04Z"><meta name="tags" content="food"><style>.x{color:red}</style></head>'
    + '<body><p>Try <b>soup</b>.</p><img src="attachments/bowl.png" alt="Bowl"><img src="data:image/png;base64,iVBORw==" alt="Icon"></body></html>';
  const result = await collectImport([
    file('Apple Notes/Recipes/Lunch.html', html, 9),
    file('Apple Notes/Recipes/attachments/bowl.png', png),
  ]);
  assert.deepEqual(result.notes, [{
    folder: 'Apple Notes/Recipes',
    body: '# Lunch\n\nTry **soup**.\n\n![Bowl](data:image/png;base64,iVBORw==)![Icon](data:image/png;base64,iVBORw==)\n\n#food\n',
    modified: 1782241504000,
  }]);
  assert.equal(result.images, 2);
});

test('shared/import-fixtures produces the exact expected Markdown for Evernote, Notion, Obsidian, and Apple Notes', async () => {
  const root = new URL('../../shared/import-fixtures/', import.meta.url);
  const spec = JSON.parse(readFileSync(new URL('expected.json', root), 'utf8')) as {
    cases: { name: string; file: string; folder: string; modified?: number; body: string }[];
  };
  for (const row of spec.cases) {
    const raw = readFileSync(new URL(row.file, root));
    const result = await collectImport([{ path: row.file, modified: 1_700_000_000_000, read: async () => Uint8Array.from(raw) }]);
    assert.equal(result.notes.length, 1, row.name);
    assert.equal(result.notes[0].folder, row.folder, row.name);
    assert.equal(result.notes[0].body, row.body, row.name);
    if (row.modified !== undefined) assert.equal(result.notes[0].modified, row.modified, row.name);
  }
});

test('Import Notes no longer reads Paprika exports; it counts them for the Recipes board', async () => {
  const recipe = JSON.stringify({ uid: 'GZ-1', hash: 'abc', name: 'Tiny' });
  const result = await collectImport([file('Tiny.paprikarecipe', recipe), file('Notes/Plan.md', '# Plan\n')]);
  assert.deepEqual(result.notes.map(note => note.body), ['# Plan\n']);
  assert.equal(result.recipes, 1);
  assert.equal(result.notes.some(note => /paprika:/.test(note.body)), false);
});
