import assert from 'node:assert/strict';
import test from 'node:test';
import { inflateSync } from 'node:zlib';
import { exportFileName, exportMargin, exportRect, exportScale, imagePDF, maxArea, maxPixels, pngScale } from '../src/mindmap/export.ts';
import { layoutMap, newNode } from '../src/mindmap/model.ts';

const text = (bytes: Uint8Array) => Buffer.from(bytes).toString('latin1');

function sample(collapsed = false) {
  return layoutMap('Plans', [
    { ...newNode('B', '', 'a0', 'Goals', 0, 'goals'), collapsed },
    newNode('B', 'goals', 'a0', 'This month', 0, 'month'),
    newNode('B', 'goals', 'a1', 'This year', 0, 'year'),
    newNode('B', '', 'a1', 'Ideas', 0, 'ideas'),
    newNode('B', '', 'a2', 'Tasks', 0, 'tasks'),
  ]);
}

test('the export area holds every node and fold badge with a margin, folded or not', () => {
  for (const folded of [false, true]) {
    const layout = sample(folded);
    const rect = exportRect(layout);
    assert.ok(rect.x <= layout.bounds.minX - exportMargin && rect.y <= layout.bounds.minY - exportMargin);
    assert.ok(rect.x + rect.width >= layout.bounds.maxX + exportMargin && rect.y + rect.height >= layout.bounds.maxY + exportMargin);
    assert.ok(Number.isInteger(rect.width) && Number.isInteger(rect.height));
  }
  assert.equal(sample(true).nodes.find(node => node.id === 'goals')?.hidden, 2);
});

test('large maps lower the pixel density so the canvas stays allocatable', () => {
  assert.equal(exportScale({ x: 0, y: 0, width: 800, height: 600 }, pngScale), pngScale);
  const wide = { x: 0, y: 0, width: 16384, height: 400 };
  assert.equal(wide.width * exportScale(wide, pngScale), maxPixels);
  const square = { x: 0, y: 0, width: 4000, height: 4000 };
  const scale = exportScale(square, pngScale);
  assert.ok(square.width * scale * square.height * scale <= maxArea + 1);
});

test('file names use the map name and drop characters a file system refuses', () => {
  assert.equal(exportFileName('Plans', 'png'), 'Plans.png');
  assert.equal(exportFileName('Q1/Q2: plans', 'pdf'), 'Q1-Q2- plans.pdf');
  assert.equal(exportFileName('   ', 'pdf'), 'Mind Map.pdf');
});

test('the PDF is one page the size of the map with the image losslessly compressed', async () => {
  const width = 3;
  const height = 2;
  const rgba = Uint8ClampedArray.from({ length: width * height * 4 }, (_, index) => (index % 4 === 3 ? 255 : index * 7 % 256));
  const pdf = await imagePDF(width, height, rgba, 150, 100);
  const body = text(pdf);
  assert.ok(body.startsWith('%PDF-1.4\n'));
  assert.ok(body.trimEnd().endsWith('%%EOF'));
  assert.match(body, /\/MediaBox \[0 0 150 100\]/);
  assert.match(body, /\/Width 3 \/Height 2 \/ColorSpace \/DeviceRGB \/BitsPerComponent 8 \/Filter \/FlateDecode/);
  assert.match(body, /\/Count 1/);

  const startxref = Number(/startxref\n(\d+)/.exec(body)![1]);
  assert.equal(body.slice(startxref, startxref + 4), 'xref');
  const offsets = [...body.slice(startxref).matchAll(/^(\d{10}) 00000 n $/gm)].map(match => Number(match[1]));
  assert.equal(offsets.length, 5);
  offsets.forEach((offset, index) => assert.ok(body.startsWith(`${index + 1} 0 obj`, offset), `object ${index + 1}`));

  const length = Number(/\/Length (\d+) >> stream\n/.exec(body)![1]);
  const start = body.indexOf('stream\n') + 'stream\n'.length;
  const rgb = inflateSync(pdf.subarray(start, start + length));
  assert.deepEqual([...rgb], [...rgba].filter((_, index) => index % 4 !== 3));
});
