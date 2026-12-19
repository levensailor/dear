import assert from 'node:assert/strict';
import test from 'node:test';
import { designBody, emptyDesign, readDesign, sheetSlots, solidBackgroundMask } from '../src/lightr.ts';

test('a wrap note keeps the vinyl, shell, and layer placement', () => {
  const design = emptyDesign();
  design.vinyl = 'clear';
  design.bodyColor = 'forestGreen';
  design.layers = [{
    id: 'layer-1', name: 'Logo', sourcePNG: 'data:image/png;base64,aaa', maskPNG: null,
    center: [120, 405], size: [8, 8], scale: 4, angle: 0.6,
    outline: { enabled: true, color: { red: 1, green: 1, blue: 1, alpha: 1 }, radius: 12 },
  }];
  const read = readDesign({ title: 'Tour wrap', body: designBody('Tour wrap', design) });
  assert.equal(read.title, 'Tour wrap');
  assert.equal(read.design.vinyl, 'clear');
  assert.equal(read.design.bodyColor, 'forestGreen');
  assert.deepEqual(read.design.layers[0].center, [120, 405]);
  assert.equal(read.design.layers[0].outline.enabled, true);
});

test('solid background removal clears an edge color and keeps the middle', () => {
  const image = { width: 4, height: 4, data: new Uint8ClampedArray(4 * 4 * 4) };
  for (let i = 0; i < 16; i += 1) {
    image.data[i * 4] = 255;
    image.data[i * 4 + 3] = 255;
  }
  image.data[(1 * 4 + 1) * 4] = 0;
  image.data[(1 * 4 + 1) * 4 + 1] = 0;
  image.data[(1 * 4 + 1) * 4 + 2] = 255;
  const mask = solidBackgroundMask(image);
  assert.ok(mask);
  assert.equal(mask!.data[0], 0);
  assert.equal(mask!.data[(1 * 4 + 1) * 4], 255);
});

test('the letter sheet places six wraps with bleed around each trim', () => {
  const slots = sheetSlots();
  assert.equal(slots.length, 6);
  assert.ok(slots[0].trim.x > slots[0].bleed.x);
  assert.ok(slots[1].bleed.x > slots[0].bleed.x);
  assert.ok(slots[2].bleed.y > slots[0].bleed.y);
});
