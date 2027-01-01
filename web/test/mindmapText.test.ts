import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  changedFields, labelName, layoutMap, mapBody, mapLabel, nodeSize, parseMap, relabelMap, renameMap, renameNode, styleNodes, type MapNode,
} from '../src/mindmap/model.ts';
import {
  cleanTitle, editorHTML, formatText, markBits, marksAt, marksIn, parseText, plainSource, plainTitle, replaceText, titleLines, titleMarks, toggleTitles,
  withMark, wrapText, type Mark, type StyledText,
} from '../src/mindmap/text.ts';

type Fixtures = {
  labels: { name: string; body: string; label: string; expected: string | null; shown: string }[];
  text: {
    parse: { source: string; runs: [string, number][]; stored: string; plain: string }[];
    format: { name: string; text: string; marks: [number, number, number][]; stored: string }[];
    wrap: { text: string; limit?: number; lines: string[] }[];
    toggle: { mark: Mark; titles: string[]; expected: string[] }[];
  };
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/mindmap-fixtures.json', import.meta.url), 'utf8')) as Fixtures;
const node = (id: string, title: string): MapNode => ({ id, board: 'B', parent: '', rank: 'a0', title, collapsed: false, color: '', rev: 1, trashed: 0, modified: 0 });
const styled = (text: string, marks: [number, number, number][]): StyledText => {
  const value: StyledText = { text, marks: new Array<number>(text.length).fill(0) };
  for (const [start, end, bits] of marks) for (let i = start; i < end; i++) value.marks[i] = bits;
  return value;
};
const runs = ({ text, marks }: StyledText) => {
  const out: [string, number][] = [];
  for (let i = 0; i < text.length; i++) {
    const last = out.at(-1);
    if (last && last[1] === marks[i]) last[0] += text[i]; else out.push([text[i], marks[i]]);
  }
  return out;
};

test('a stored title reads into the shared styles, and its stored and plain forms match every client', () => {
  for (const item of fixtures.text.parse) {
    assert.deepEqual(runs(parseText(item.source)), item.runs, item.source);
    assert.equal(cleanTitle(item.source), item.stored, item.source);
    assert.equal(cleanTitle(item.stored), item.stored, `stored again: ${item.source}`);
    assert.equal(plainTitle(item.stored), item.plain, item.source);
  }
});

test('styled text is stored with its markup, and reads back the same', () => {
  for (const item of fixtures.text.format) {
    assert.equal(formatText(styled(item.text, item.marks)), item.stored, item.name);
    assert.equal(parseText(item.stored).text, item.text, item.name);
    assert.equal(formatText(parseText(item.stored)), item.stored, item.name);
  }
});

test('every mix of styles and awkward characters survives being stored', () => {
  const words = ['*', '\\', '<u>', '</u>', 'a', ' b', '\n', '**', '<'];
  let seed = 7;
  const next = (limit: number) => { seed = (seed * 48271) % 2147483647; return seed % limit; };
  for (let round = 0; round < 400; round++) {
    const text = Array.from({ length: 1 + next(7) }, () => words[next(words.length)]).join('');
    const value: StyledText = { text, marks: Array.from({ length: text.length }, () => next(8)) };
    const back = parseText(formatText(value));
    assert.equal(back.text, text, JSON.stringify(value));
    for (let i = 0; i < text.length; i++) if (text[i].trim()) assert.equal(back.marks[i], value.marks[i], `${JSON.stringify(value)} at ${i}`);
  }
});

test('lines wrap between words after 40 characters, and a longer word is split', () => {
  for (const item of fixtures.text.wrap) {
    const lines = wrapText(item.text, item.limit);
    assert.deepEqual(lines.map(line => item.text.slice(line.start, line.end)), item.lines, item.text);
    assert.equal(lines[0].start, 0);
    lines.slice(1).forEach((line, i) => assert.equal(line.start, lines[i].next, item.text));
  }
});

test('a title draws on the lines its node was sized for', () => {
  const title = 'An **extremely long** branch title that will *clamp at the maximum width*';
  assert.deepEqual(titleLines(title), [
    [{ text: 'An ', marks: 0 }, { text: 'extremely long', marks: markBits.bold }, { text: ' branch title that will', marks: 0 }],
    [{ text: 'clamp at the maximum width', marks: markBits.italic }],
  ]);
  assert.deepEqual(nodeSize(title), { width: 348, height: 50 });
  assert.deepEqual(nodeSize(title, true), { width: 428, height: 68 });
  assert.deepEqual(nodeSize('Goals'), { width: 72, height: 34 }, 'a short title keeps the size it always had');
  const drawn = layoutMap('Map', [node('A', title)]).nodes[1];
  assert.deepEqual([drawn.title, drawn.width, drawn.height], [title, 348, 50]);
});

test('a style goes on a set of titles together, and comes off only when all of them have it', () => {
  for (const item of fixtures.text.toggle) assert.deepEqual(toggleTitles(item.titles, item.mark), item.expected, `${item.mark}: ${item.titles.join(', ')}`);
  assert.equal(titleMarks('***one** two*'), markBits.italic);
  assert.equal(titleMarks(''), 0);
});

test('styling nodes changes only their titles, skips trashed ones, and carries the map center along', () => {
  const nodes = [node('A', 'Goals'), node('B', '**Plans**'), { ...node('T', 'Gone'), trashed: 4 }];
  const all = styleNodes(nodes, ['A', 'B', 'T'], 'bold', 9);
  assert.deepEqual(all.nodes.map(item => [item.id, item.title, item.rev, item.modified]), [['A', '**Goals**', 2, 9]], 'a node that already has the style is left alone');
  assert.equal(all.label, undefined);
  assert.deepEqual(changedFields(nodes[0], all.nodes[0]), ['title']);
  const center = styleNodes(nodes, ['A'], 'underline', 9, 'My map');
  assert.deepEqual([center.nodes[0].title, center.label], ['<u>Goals</u>', '<u>My map</u>']);
  assert.deepEqual(styleNodes(nodes, [], 'bold', 9), { nodes: [] });
});

test('renaming keeps line breaks and styles, and ignores an edit that changes nothing', () => {
  const plain = node('A', 'Goals');
  const renamed = renameNode(plain, '  **Goals** \n for 2027 ', 5)!;
  assert.equal(renamed.title, '**Goals**\n for 2027');
  assert.equal(renameNode(renamed, '**Goals**\n for 2027\n', 6), undefined);
  assert.equal(renameNode(plain, ' \n ', 6), undefined);
});

test('the map center keeps its styles and line breaks beside the plain name', () => {
  for (const item of fixtures.labels) {
    assert.equal(relabelMap(item.body, item.label) ?? null, item.expected, item.name);
    const doc = parseMap(item.expected ?? item.body)!;
    assert.equal(mapLabel(doc), item.shown, item.name);
    assert.equal(labelName(item.shown), doc.name, item.name);
    assert.equal(mapBody(doc), item.expected ?? item.body, item.name);
  }
  const body = '# Plans\n\n<!-- dear-mindmap {"v":1,"label":"*Plans*"} -->\n';
  assert.equal(renameMap(body, 'Trips'), '# Trips\n\n<!-- dear-mindmap {"v":1} -->\n', 'a new name drops the old styles');
  assert.equal(mapLabel({ name: 'A *b* c', version: 1 }), 'A \\*b\\* c', 'stars in a name are only stars');
  assert.equal(plainTitle(plainSource('A *b* c')), 'A *b* c');
});

test('typing takes the style before the caret, and a selection reports the styles all of it has', () => {
  const value = parseText('**Bold** and\n*slanted*');
  assert.deepEqual([0, 4, 5, 9].map(offset => marksAt(value, offset)), [1, 1, 0, 2], 'the start of a line takes the style after it');
  assert.equal(marksIn(value, 0, 4), markBits.bold);
  assert.equal(marksIn(value, 0, 6), 0);
  assert.equal(marksIn(value, 4, 5), 0, 'white space alone has no style to report');
  assert.equal(formatText(withMark(value, 'underline', true, 0, 8)), '**<u>Bold** and</u>\n*slanted*');
  assert.equal(formatText(replaceText(value, 4, 8, ' or', 0)), '**Bold** or\n*slanted*');
});

test('the open title wraps on the page where the map wraps it, without adding characters to the text', () => {
  const long = 'An extremely long branch title that will clamp at the maximum width';
  assert.equal(editorHTML(parseText(long)), 'An extremely long branch title that will<span class="mindmap-wrap"> </span>clamp at the maximum width');
  assert.equal(editorHTML(parseText('1234567890123456789012345678901234567890x')), '1234567890123456789012345678901234567890<span class="mindmap-wrap"></span>x');
  assert.equal(editorHTML(parseText('**a** & *<b>*')), '<b>a</b> &amp; <i>&lt;b&gt;</i>');
  assert.equal(editorHTML(parseText('one\n')), 'one\n<br>', 'a line break at the end keeps its empty line open');
  assert.equal(editorHTML(parseText('')), '');
});
