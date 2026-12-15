import assert from 'node:assert/strict';
import test from 'node:test';
import { imageMarkdown, imagePasteWins, parseLayout } from '../src/pasteImage.ts';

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
});
