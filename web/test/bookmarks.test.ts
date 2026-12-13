import assert from 'node:assert/strict';
import test from 'node:test';
import { folderName } from '../src/library.ts';
import {
  bookmarkBody,
  bookmarkRoots,
  holdBulkDeletes,
  isBookmarksFolder,
  isFolderMarkerPath,
  parseBookmark,
  planBookmarks,
  type BookmarkNote,
  type RemoteNode,
} from '../src/bookmarks.ts';

const now = 1_000_000;
const settled = now - 10_000;

function note(partial: Partial<BookmarkNote> & Pick<BookmarkNote, 'id' | 'title' | 'parentPath'>): BookmarkNote {
  return {
    url: '',
    trashed: false,
    modified: settled,
    editing: false,
    marker: false,
    ...partial,
  };
}

function bar(): RemoteNode[] {
  return [
    { id: '1', parentId: '0', title: 'Bookmarks Bar' },
    { id: '2', parentId: '0', title: 'Other Bookmarks' },
    { id: '3', parentId: '0', title: 'Mobile Bookmarks' },
  ];
}

test('Bookmarks is a reserved folder name and a marker file stays hidden', () => {
  assert.equal(folderName('Bookmarks'), undefined);
  assert.equal(folderName('Bookmarks 2'), undefined);
  assert.equal(isFolderMarkerPath('Bookmarks/Bookmarks Bar/_folder.md'), true);
  assert.equal(parseBookmark(bookmarkBody('Pie', 'https://example.com/pie')).url, 'https://example.com/pie');
  assert.deepEqual(bookmarkRoots(['Bookmarks/Bookmarks Bar', 'Notes']), ['Bookmarks']);
  assert.equal(isBookmarksFolder('Bookmarks/Bookmarks Bar', ['Bookmarks']), true);
});

test('a new Chrome bookmark becomes a note in its folder', () => {
  const actions = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [],
    links: [],
    now,
  });
  assert.deepEqual(actions.filter(action => action.type === 'createNote').map(action => ({
    chromeId: action.type === 'createNote' ? action.chromeId : '',
    folderPath: action.type === 'createNote' ? action.folderPath : '',
    title: action.type === 'createNote' ? action.title : '',
    url: action.type === 'createNote' ? action.url : '',
    marker: action.type === 'createNote' ? action.marker : false,
  })), [
    { chromeId: '1', folderPath: 'Bookmarks Bar', title: 'Bookmarks Bar', url: '', marker: true },
    { chromeId: '2', folderPath: 'Other Bookmarks', title: 'Other Bookmarks', url: '', marker: true },
    { chromeId: '3', folderPath: 'Mobile Bookmarks', title: 'Mobile Bookmarks', url: '', marker: true },
    { chromeId: '9', folderPath: 'Bookmarks Bar', title: 'Pie', url: 'https://example.com/pie', marker: false },
  ]);
});

test('an empty Chrome folder is kept with a hidden marker', () => {
  const actions = planBookmarks({
    nodes: [...bar(), { id: '8', parentId: '1', title: 'Recipes' }],
    notes: [],
    links: [],
    now,
  });
  const created = actions.filter(action => action.type === 'createNote' && action.folderPath === 'Bookmarks Bar/Recipes');
  assert.equal(created.length, 1);
  assert.equal(created[0]?.type === 'createNote' && created[0].marker, true);
});

test('a Chrome title change updates the note, and a note title change updates Chrome', () => {
  const remote = [...bar(), { id: '9', parentId: '1', title: 'Cake', url: 'https://example.com/pie' }];
  const local = note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' });
  const base = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [local],
    links: [],
    now,
  }).find(action => action.type === 'link' && action.noteId === 'n1');
  assert.equal(base?.type === 'link', true);
  const hash = base?.type === 'link' ? base.baseHash : '';
  const pulled = planBookmarks({ nodes: remote, notes: [local], links: [{ noteId: 'n1', chromeId: '9', baseHash: hash }], now });
  assert.equal(pulled.some(action => action.type === 'pull' && action.noteId === 'n1' && action.title === 'Cake'), true);
  const pushed = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [note({ id: 'n1', title: 'Tart', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: hash }],
    now,
  });
  assert.equal(pushed.some(action => action.type === 'push' && action.noteId === 'n1' && action.title === 'Tart'), true);
});

test('when both sides changed, the note wins and Chrome is kept as a conflict copy', () => {
  const agreed = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [],
    now,
  }).find(action => action.type === 'link' && action.noteId === 'n1');
  const hash = agreed?.type === 'link' ? agreed.baseHash : '';
  const actions = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/cake' }],
    notes: [note({ id: 'n1', title: 'Tart', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: hash }],
    now,
  });
  assert.equal(actions.some(action => action.type === 'push' && action.title === 'Tart'), true);
  assert.equal(actions.some(action => action.type === 'conflictCopy' && action.title === 'Pie' && action.url === 'https://example.com/cake'), true);
});

test('removing a bookmark in Chrome trashes its note, and trashing the note deletes the bookmark', () => {
  const hash = 'agreed';
  const trashed = planBookmarks({
    nodes: bar(),
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: hash }],
    now,
  });
  assert.equal(trashed.some(action => action.type === 'trashNote' && action.noteId === 'n1'), true);
  const deleted = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar', trashed: true })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: hash }],
    now,
  });
  assert.equal(deleted.some(action => action.type === 'deleteChrome' && action.chromeId === '9'), true);
});

test('a new note with a URL becomes a bookmark, and a note without one is left alone', () => {
  const made = planBookmarks({
    nodes: bar(),
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [],
    now,
  });
  assert.equal(made.some(action => action.type === 'pushNew' && action.noteId === 'n1'), true);
  const blank = planBookmarks({
    nodes: bar(),
    notes: [note({ id: 'n2', title: 'Untitled', url: '', parentPath: 'Bookmarks Bar' })],
    links: [],
    now,
  });
  assert.equal(blank.some(action => action.type === 'pushNew'), false);
});

test('moving a note moves the bookmark, and a missing folder is created first', () => {
  const agreed = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [],
    now,
  }).find(action => action.type === 'link' && action.noteId === 'n1');
  const hash = agreed?.type === 'link' ? agreed.baseHash : '';
  const actions = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie' }],
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar/Recipes' })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: hash }],
    now,
  });
  assert.equal(actions.some(action => action.type === 'ensureFolder' && action.folderPath === 'Bookmarks Bar/Recipes'), true);
  assert.equal(actions.some(action => action.type === 'push' && action.noteId === 'n1' && action.folderPath === 'Bookmarks Bar/Recipes'), true);
});

test('typing, conflict copies, separators, and locked bookmarks are not written back', () => {
  const typing = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Cake', url: 'https://example.com/pie' }],
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar', editing: true })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: 'old' }],
    now,
  });
  assert.equal(typing.some(action => action.type === 'pull' || action.type === 'push'), false);
  const copy = planBookmarks({
    nodes: bar(),
    notes: [note({ id: 'n3', title: 'Pie (conflict copy)', url: 'https://example.com/old', parentPath: 'Bookmarks Bar' })],
    links: [],
    now,
  });
  assert.equal(copy.some(action => action.type === 'pushNew'), false);
  const separator = planBookmarks({
    nodes: [...bar(), { id: '7', parentId: '1', title: '', separator: true }],
    notes: [],
    links: [],
    now,
  });
  assert.equal(separator.some(action => action.type === 'createNote' && action.chromeId === '7'), false);
  const locked = planBookmarks({
    nodes: [...bar(), { id: '9', parentId: '1', title: 'Pie', url: 'https://example.com/pie', unmodifiable: true }],
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar', trashed: true })],
    links: [{ noteId: 'n1', chromeId: '9', baseHash: 'old' }],
    now,
  });
  assert.equal(locked.some(action => action.type === 'deleteChrome'), false);
  assert.equal(locked.some(action => action.type === 'unlink' && action.noteId === 'n1'), true);
});

test('a cleared Chrome id leaves the note free to be created again', () => {
  const actions = planBookmarks({
    nodes: bar(),
    notes: [note({ id: 'n1', title: 'Pie', url: 'https://example.com/pie', parentPath: 'Bookmarks Bar' })],
    links: [{ noteId: 'n1', chromeId: '', baseHash: '' }],
    now,
  });
  assert.equal(actions.some(action => action.type === 'pushNew' && action.noteId === 'n1'), true);
  assert.equal(actions.some(action => action.type === 'trashNote' || action.type === 'unlink'), false);
});

test('more than three Chrome deletes wait, and a sudden empty tree does not trash the library', () => {
  const deletes = [1, 2, 3, 4].map(n => ({ type: 'deleteChrome' as const, noteId: `n${n}`, chromeId: `${n}`, title: `Item ${n}` }));
  const held = holdBulkDeletes([...deletes, { type: 'link', noteId: 'x', chromeId: '1', baseHash: 'h' }], 4);
  assert.equal(held.pending.length, 4);
  assert.equal(held.actions.some(action => action.type === 'deleteChrome'), false);
  const trashes = [1, 2, 3, 4].map(n => ({ type: 'trashNote' as const, noteId: `n${n}`, title: `Item ${n}` }));
  const kept = holdBulkDeletes(trashes, 4);
  assert.equal(kept.actions.some(action => action.type === 'trashNote'), false);
  assert.match(kept.warning ?? '', /kept those notes/);
});
