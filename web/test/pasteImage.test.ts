import assert from 'node:assert/strict';
import test from 'node:test';
import { expandImageSpan, imageMarkdown, imagePasteWins, parseLayout } from '../src/pasteImage.ts';

const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
const file = { type: 'image/png' } as File;

test('a pasted picture becomes a data URL and a paragraph of text still wins', () => {
  assert.match(imageMarkdown('image/png', png, 'pixel'), /^!\[pixel\]\(data:image\/png;base64,/);
  assert.equal(imageMarkdown('text/html', png), '');
  assert.equal(imagePasteWins('', [file]), true);
  assert.equal(imagePasteWins('https://example.com/shot.png', [file]), true);
  assert.equal(imagePasteWins('a paragraph\nof text', [file]), false);
  assert.equal(imagePasteWins('just words', [file]), false);
  assert.equal(parseLayout('320 36 72')?.y, 72);
  assert.equal(parseLayout('nope'), undefined);
  assert.match(imageMarkdown('image/png', png, 'pixel', { width: 320, x: 36, y: 72 }), / "320 36 72"\)$/);
  const inline = 'See ![a](assets/a.png) here';
  const inlineSpan = expandImageSpan(inline, inline.indexOf('assets'), inline.indexOf('assets') + 1);
  assert.equal(inline.slice(inlineSpan.start, inlineSpan.end), '![a](assets/a.png)');
  const block = 'Hello\n![a](assets/a.png)\nNext';
  const blockSpan = expandImageSpan(block, block.indexOf('![' ) + 2, block.indexOf('![') + 3);
  assert.equal(block.slice(blockSpan.start, blockSpan.end), '![a](assets/a.png)\n');
  assert.deepEqual(expandImageSpan('hello', 1, 2), { start: 1, end: 2 });
});
