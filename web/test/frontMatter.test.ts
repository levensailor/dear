import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { conflictCopyBody, frontMatterProperties, frontMatterStrip, frontMatterTags, fromSourceText, noteTitle, retitled, sourceText, splitFrontMatter, titleParts, yamlString, type FrontMatterValue } from '../src/frontMatter.ts';
import { conflictCopy, noteExcerpt, noteFromFields, splitTitleHeading, withTitle } from '../src/library.ts';

type Fixture = {
  name: string; body: string; head: string; properties: { key: string; value: FrontMatterValue }[];
  title: string; tags: string[]; heading: string; renamed: { to: string; body: string }; conflictCopy: string;
};

type Scalar = { name: string; text: string; yaml: string; decoded?: string };

const { notes, scalars } = JSON.parse(readFileSync(new URL('../../shared/frontmatter-fixtures.json', import.meta.url), 'utf8')) as { notes: Fixture[]; scalars: Scalar[] };

test('a written value stays on one line and reads back as written, so it can never add a key or close the block', () => {
  for (const scalar of scalars) {
    const yaml = yamlString(scalar.text);
    assert.equal(yaml, scalar.yaml, scalar.name);
    assert.ok(!/[\r\n]/.test(yaml), scalar.name);
    const head = splitFrontMatter(`---\nvalue: ${yaml}\nafter: kept\n---\n`).head;
    assert.deepEqual(frontMatterProperties(head), [{ key: 'value', value: scalar.decoded ?? scalar.text }, { key: 'after', value: 'kept' }], scalar.name);
  }
});

test('front matter parses like the shared fixtures the Mac and iPhone also check', () => {
  for (const note of notes) {
    const { head, rest } = splitFrontMatter(note.body);
    assert.equal(head, note.head, note.name);
    assert.equal(head + rest, note.body, note.name);
    assert.deepEqual(frontMatterProperties(head), note.properties, note.name);
    assert.deepEqual(frontMatterTags(frontMatterProperties(head)), note.tags, note.name);
    assert.equal(noteTitle(note.body), note.title, note.name);
    assert.equal(noteFromFields('F', 'Inbox/F.md', note.body, 1, false).title, note.title, note.name);
    for (const tag of note.tags) assert.ok(noteFromFields('F', 'Inbox/F.md', note.body, 1, false).tags.includes(tag), note.name);
  }
});

test('renames and conflict copies keep the front matter a fence', () => {
  for (const note of notes) {
    assert.equal(retitled(note.body, note.renamed.to), note.renamed.body, note.name);
    assert.equal(withTitle(note.body, note.renamed.to), note.renamed.body, note.name);
    assert.equal(noteTitle(note.renamed.body), note.renamed.to, note.name);
    assert.equal(conflictCopyBody(note.body), note.conflictCopy, note.name);
    assert.equal(conflictCopy(note.body), note.conflictCopy, note.name);
  }
});

test('the title heading hides once, the front matter stays raw in source, and edits round-trip byte for byte', () => {
  for (const note of notes) {
    const parts = titleParts(note.body);
    assert.equal(parts.front, note.head, note.name);
    assert.equal(parts.heading, note.heading, note.name);
    assert.equal(parts.front + parts.heading + parts.rest, note.body, note.name);
    const split = splitTitleHeading(note.body);
    assert.equal(split.prefix + split.rest, note.body, note.name);
    const source = sourceText(note.body);
    assert.ok(source.startsWith(note.head), note.name);
    assert.equal(fromSourceText(note.body, source), note.body, note.name);
  }
  const body = '---\ntags: [a]\n---\n# Title\n\nText\n';
  assert.equal(sourceText(body), '---\ntags: [a]\n---\n\nText\n');
  assert.equal(fromSourceText(body, '---\ntags: [a, b]\n---\n\nText!\n'), '---\ntags: [a, b]\n---\n# Title\n\nText!\n');
  assert.equal(fromSourceText(body, 'No fence\n'), '# Title\nNo fence\n');
});

test('the strip never repeats the title and the list preview skips the block', () => {
  const body = '---\ntitle: Trip\ntags: [travel]\nplace: Kyoto\n---\nWe landed early.\nTrains were quiet.\n';
  assert.deepEqual(frontMatterStrip(frontMatterProperties(splitFrontMatter(body).head)), { tags: ['travel'], rows: [{ key: 'place', text: 'Kyoto' }] });
  assert.equal(noteExcerpt(body), 'Trains were quiet.');
});
