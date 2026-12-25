import assert from 'node:assert/strict';
import test from 'node:test';
import { carriesFiles, fitSize, isPhotoFile, photoEdges, photoFileLimit, photoFromTransfer, smallestFit } from '../src/giftPhoto.ts';
import { giftLimits } from '../src/gifts.ts';

const jpeg = (length: number) => 'data:image/jpeg;base64,' + 'A'.repeat(length);

test('a photo fits inside the thumbnail edge and is never enlarged', () => {
  assert.deepEqual(fitSize(1000, 800, 240), { width: 240, height: 192 });
  assert.deepEqual(fitSize(300, 900, 240), { width: 80, height: 240 });
  assert.deepEqual(fitSize(100, 50, 240), { width: 100, height: 50 });
  assert.deepEqual(fitSize(5000, 1, 240), { width: 240, height: 1 });
  assert.deepEqual(fitSize(0, 10, 240), { width: 0, height: 0 });
});

test('the thumbnail lowers quality, then the edge, until it fits the stored limit', () => {
  const tried: [number, number][] = [];
  const url = smallestFit((edge, quality) => {
    tried.push([edge, quality]);
    return jpeg(edge === 180 && quality === 0.7 ? 1000 : giftLimits.image);
  });
  assert.equal(url, jpeg(1000));
  assert.deepEqual(tried.slice(0, 2), [[photoEdges[0], 0.82], [photoEdges[0], 0.7]]);
  assert.deepEqual(tried.at(-1), [180, 0.7]);
  assert.equal(smallestFit(() => jpeg(giftLimits.image)), '');
  assert.equal(smallestFit(() => 'data:image/png;base64,AAAA'), '');
});

test('only raster images of a sensible size are taken from a paste or drop', () => {
  assert.ok(isPhotoFile({ type: 'image/jpeg', size: 10 }));
  assert.ok(isPhotoFile({ type: 'IMAGE/PNG', size: photoFileLimit }));
  assert.ok(!isPhotoFile({ type: 'image/svg+xml', size: 10 }));
  assert.ok(!isPhotoFile({ type: 'text/plain', size: 10 }));
  assert.ok(!isPhotoFile({ type: 'image/png', size: 0 }));
  assert.ok(!isPhotoFile({ type: 'image/png', size: photoFileLimit + 1 }));

  const text = new File(['hi'], 'note.txt', { type: 'text/plain' });
  const svg = new File(['<svg/>'], 'x.svg', { type: 'image/svg+xml' });
  const photo = new File(['pixels'], 'mug.png', { type: 'image/png' });
  const transfer = (files: File[], items: File[] = [], types = ['Files']) => ({
    files, types, items: items.map(file => ({ kind: 'file', getAsFile: () => file })),
  }) as unknown as DataTransfer;
  assert.equal(photoFromTransfer(transfer([text, svg, photo])), photo);
  assert.equal(photoFromTransfer(transfer([], [text, photo])), photo);
  assert.equal(photoFromTransfer(transfer([text])), null);
  assert.equal(photoFromTransfer(null), null);
  assert.ok(carriesFiles(transfer([photo])));
  assert.ok(!carriesFiles(transfer([], [], ['text/plain'])));
});
