import assert from 'node:assert/strict';
import test from 'node:test';
import { autoAddPageMarkers, fitFontSize, readSong, renderInlineMarkers, songBody, songTitleSize, splitByPageMarkers } from '../src/songs.ts';

test('page markers split a song the way the iPhone stage view does', () => {
  const pages = splitByPageMarkers('one\n#####\ntwo\nthree');
  assert.deepEqual(pages, ['one', 'two\nthree']);
  assert.match(renderInlineMarkers('say **pink** and ~~green~~'), /<mark class="pink">pink<\/mark>/);
  assert.match(renderInlineMarkers('say **pink** and ~~green~~'), /<mark class="green">green<\/mark>/);
});

test('automatic page breaks stay under the iPhone line and character limits', () => {
  const lines = Array.from({ length: 30 }, (_, index) => `line ${index}`);
  const paged = autoAddPageMarkers(lines.join('\n'));
  const pages = splitByPageMarkers(paged);
  assert.equal(pages.length, 2);
  assert.equal(pages[0].split('\n').length, 28);
});

test('a song note keeps the title, lyrics, order, and chord pills', () => {
  const body = songBody('Start a Fire', 'verse\n#####\nchorus', {
    startsOn: 'Bm',
    hidden: false,
    sort: 3,
    tabs: { version: 1, pages: [{ pageIndex: 1, notes: [{ id: 'p1', note: 'Bm', x: 0.2, y: 0.4 }] }] },
  });
  const song = readSong({ title: 'Start a Fire', body });
  assert.equal(song.title, 'Start a Fire');
  assert.equal(song.lyrics, 'verse\n#####\nchorus');
  assert.equal(song.fields.sort, 3);
  assert.equal(song.fields.startsOn, 'Bm');
  assert.equal(song.fields.tabs.pages[0].notes[0].note, 'Bm');
  assert.equal(splitByPageMarkers(song.lyrics).length, 2);
});

test('a song name grows to the pill height and shrinks to its width', () => {
  const { min, max } = songTitleSize;
  assert.equal(fitFontSize(110, 60), max);
  assert.equal(fitFontSize(110, 110), max);
  assert.equal(fitFontSize(110, 220), max / 2);
  assert.ok(fitFontSize(110, 165) * 165 / max <= 110);
  assert.equal(fitFontSize(110, 10_000), min);
  assert.equal(fitFontSize(0, 120), max);
});
