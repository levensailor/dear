/** Two-way bookmark sync for Chrome and Raindrop. The Mac app ports these same rules. */

export type RemoteNode = {
  id: string;
  parentId: string | null;
  title: string;
  url?: string;
  unmodifiable?: boolean;
  separator?: boolean;
  /** Fields beyond the title and URL that take part in the merge. Chrome has none. */
  extra?: string;
};

export type BookmarkNote = {
  id: string;
  title: string;
  url: string;
  /** Folder path under the Bookmarks integration. A marker's path is the folder it keeps. */
  parentPath: string;
  trashed: boolean;
  modified: number;
  editing: boolean;
  marker: boolean;
  extra?: string;
};

export type BookmarkLink = { noteId: string; chromeId: string; baseHash: string };

export type BookmarkAction =
  | { type: 'createNote'; chromeId: string; folderPath: string; title: string; url: string; marker: boolean }
  | { type: 'pull'; noteId: string; chromeId: string; folderPath: string; title: string; url: string; marker: boolean }
  | { type: 'link'; noteId: string; chromeId: string; baseHash: string }
  | { type: 'push'; noteId: string; chromeId: string; folderPath: string; title: string; url: string; marker: boolean }
  | { type: 'pushNew'; noteId: string; folderPath: string; title: string; url: string; marker: boolean }
  | { type: 'ensureFolder'; folderPath: string }
  | { type: 'deleteChrome'; noteId: string; chromeId: string; title: string }
  | { type: 'trashNote'; noteId: string; title: string }
  | { type: 'unlink'; noteId: string }
  | { type: 'conflictCopy'; chromeId: string; folderPath: string; title: string; url: string };

type View = { title: string; url: string; hashParent: string; folderPath: string; marker: boolean; unmodifiable: boolean; extra: string };

const chromeRoot = '0';

export function bookmarkBody(title: string, url: string): string {
  const name = title.trim() || 'Untitled';
  if (!url.trim()) return `# ${name}\n`;
  return `# ${name}\n\n${url.trim()}\n`;
}

export function parseBookmark(body: string): { title: string; url: string } {
  const lines = body.replace(/\r\n/g, '\n').split('\n');
  const heading = lines.find(line => line.trim())?.trim().replace(/^#+\s*/, '').trim() ?? '';
  const url = lines.map(line => line.trim()).find(line => /^https?:\/\//i.test(line)) ?? '';
  return { title: heading, url };
}

export function isFolderMarkerPath(path: string): boolean {
  return path.split('/').pop()?.toLowerCase() === '_folder.md';
}

const bookmarkRoot = /^Bookmarks(?: \d+)?$/;

/** Top-level Bookmarks folders, including "Bookmarks 2". */
export function bookmarkRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => bookmarkRoot.test(folder)))].sort();
}

export function isBookmarksFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && bookmarkRoot.test(top);
}

const encoder = new TextEncoder();

/** Two FNV-1a 32-bit passes over the UTF-8 bytes. The Swift port computes the same value. */
export function syncDigest(text: string): string {
  let a = 0x811c9dc5;
  let b = 0x050c5d1f;
  for (const byte of encoder.encode(text)) {
    a = Math.imul(a ^ byte, 0x01000193) >>> 0;
    b = Math.imul(b ^ byte, 0x01000193) >>> 0;
  }
  return `r1-${a.toString(16).padStart(8, '0')}${b.toString(16).padStart(8, '0')}`;
}

/** The merge base. Chrome keeps the readable form; a source with extra fields stores a digest of all of them. */
export function bookmarkSnapshot(title: string, url: string, parentPath: string, extra = ''): string {
  if (!extra) return `${title}\0${url}\0${parentPath}`;
  return syncDigest(`${title}\0${url}\0${parentPath}\0${extra}`);
}

function localView(note: BookmarkNote): View {
  if (note.marker) {
    const parts = note.parentPath.split('/').filter(Boolean);
    const title = parts.pop() || note.title;
    return { title, url: '', hashParent: parts.join('/'), folderPath: note.parentPath, marker: true, unmodifiable: false, extra: note.extra ?? '' };
  }
  return { title: note.title, url: note.url, hashParent: note.parentPath, folderPath: note.parentPath, marker: false, unmodifiable: false, extra: note.extra ?? '' };
}

function adoptKey(view: View): string {
  if (view.marker) return `folder\0${view.folderPath}`;
  return `url\0${view.hashParent}\0${view.title}\0${view.url}`;
}

function index(nodes: RemoteNode[]) {
  const visible = nodes.filter(node => !node.separator && node.id !== chromeRoot);
  const byId = new Map(visible.map(node => [node.id, node]));
  const full = new Map<string, string>();
  const folderFull = (id: string, seen = new Set<string>()): string => {
    const cached = full.get(id);
    if (cached != null) return cached;
    const node = byId.get(id);
    if (!node || node.url != null) return '';
    if (seen.has(id)) return node.title;
    seen.add(id);
    const parent = node.parentId ? byId.get(node.parentId) : undefined;
    if (!parent || parent.url != null || node.parentId === chromeRoot) {
      full.set(id, node.title);
      return node.title;
    }
    const above = folderFull(node.parentId!, seen);
    const path = above ? `${above}/${node.title}` : node.title;
    full.set(id, path);
    return path;
  };
  const viewOf = (node: RemoteNode): View | undefined => {
    if (node.url == null) {
      const folderPath = folderFull(node.id);
      const parts = folderPath.split('/').filter(Boolean);
      const title = parts.pop() || node.title;
      return { title, url: '', hashParent: parts.join('/'), folderPath, marker: true, unmodifiable: node.unmodifiable === true, extra: node.extra ?? '' };
    }
    const parent = node.parentId ? byId.get(node.parentId) : undefined;
    const hashParent = parent && parent.url == null ? folderFull(parent.id) : '';
    return { title: node.title, url: node.url, hashParent, folderPath: hashParent, marker: false, unmodifiable: node.unmodifiable === true, extra: node.extra ?? '' };
  };
  return { visible, viewOf };
}

export function planBookmarks(input: { nodes: RemoteNode[]; notes: BookmarkNote[]; links: BookmarkLink[]; now: number }): BookmarkAction[] {
  const actions: BookmarkAction[] = [];
  const liveLinks = input.links.filter(link => link.chromeId !== '');
  const { visible, viewOf } = index(input.nodes);
  const remote = new Map<string, View>();
  for (const node of visible) {
    const view = viewOf(node);
    if (view) remote.set(node.id, view);
  }
  const notes = new Map(input.notes.map(note => [note.id, note]));
  const knownFolders = new Set([...remote.values()].filter(view => view.marker).map(view => view.folderPath));
  const ensured = new Set<string>();

  const ensure = (folderPath: string) => {
    if (!folderPath) return;
    const parts = folderPath.split('/');
    let path = '';
    for (const part of parts) {
      path = path ? `${path}/${part}` : part;
      if (knownFolders.has(path) || ensured.has(path)) continue;
      ensured.add(path);
      actions.push({ type: 'ensureFolder', folderPath: path });
    }
  };

  const reconcile = (note: BookmarkNote, view: View, chromeId: string, base: string | undefined) => {
    const local = localView(note);
    const localHash = bookmarkSnapshot(local.title, local.url, local.hashParent, local.extra);
    const remoteHash = bookmarkSnapshot(view.title, view.url, view.hashParent, view.extra);
    if (localHash === remoteHash) {
      if (base !== remoteHash) actions.push({ type: 'link', noteId: note.id, chromeId, baseHash: remoteHash });
      return;
    }
    const localChanged = localHash !== base;
    const remoteChanged = remoteHash !== base;
    if (view.unmodifiable && localChanged) {
      if (remoteChanged) actions.push({ type: 'pull', noteId: note.id, chromeId, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker });
      return;
    }
    const parentToEnsure = local.marker ? local.hashParent : local.folderPath;
    if (localChanged && !remoteChanged) {
      ensure(parentToEnsure);
      actions.push({ type: 'push', noteId: note.id, chromeId, folderPath: local.folderPath, title: local.title, url: local.url, marker: local.marker });
    } else if (remoteChanged && !localChanged) {
      actions.push({ type: 'pull', noteId: note.id, chromeId, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker });
    } else {
      ensure(parentToEnsure);
      actions.push({ type: 'push', noteId: note.id, chromeId, folderPath: local.folderPath, title: local.title, url: local.url, marker: local.marker });
      actions.push({ type: 'conflictCopy', chromeId, folderPath: view.folderPath, title: view.title, url: view.url });
    }
  };

  const usedChrome = new Set<string>();
  for (const link of liveLinks) {
    usedChrome.add(link.chromeId);
    const view = remote.get(link.chromeId);
    const note = notes.get(link.noteId);
    if (!view) {
      if (note && !note.trashed) actions.push({ type: 'trashNote', noteId: link.noteId, title: note.marker ? localView(note).title : note.title });
      else actions.push({ type: 'unlink', noteId: link.noteId });
      continue;
    }
    if (!note || note.trashed) {
      if (view.unmodifiable) actions.push({ type: 'unlink', noteId: link.noteId });
      else actions.push({ type: 'deleteChrome', noteId: link.noteId, chromeId: link.chromeId, title: note?.title || view.title });
      continue;
    }
    if (note.editing) continue;
    reconcile(note, view, link.chromeId, link.baseHash);
  }

  const waiting = new Map<string, BookmarkNote[]>();
  for (const note of input.notes) {
    if (liveLinks.some(link => link.noteId === note.id) || note.trashed || note.editing) continue;
    if (note.title.endsWith(' (conflict copy)')) continue;
    const view = localView(note);
    const key = adoptKey(view);
    waiting.set(key, [...(waiting.get(key) ?? []), note]);
  }

  const creates: BookmarkAction[] = [];
  for (const node of visible) {
    if (usedChrome.has(node.id)) continue;
    const view = remote.get(node.id);
    if (!view) continue;
    const bucket = waiting.get(adoptKey(view));
    const note = bucket?.shift();
    if (note) {
      usedChrome.add(node.id);
      reconcile(note, view, node.id, undefined);
      continue;
    }
    creates.push({ type: 'createNote', chromeId: node.id, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker });
  }
  actions.push(...creates.filter(action => action.type === 'createNote' && action.marker));
  actions.push(...creates.filter(action => action.type === 'createNote' && !action.marker));

  const adopted = new Set(input.notes.filter(note => usedChrome.size && liveLinks.some(link => link.noteId === note.id)).map(note => note.id));
  for (const buckets of waiting.values()) {
    for (const note of buckets) {
      if (adopted.has(note.id)) continue;
      if (note.editing || note.trashed || note.title.endsWith(' (conflict copy)')) continue;
      if (input.now - note.modified < 5000) continue;
      const view = localView(note);
      if (!view.marker && !view.url.trim()) continue;
      if (!view.title.trim()) continue;
      ensure(view.marker ? view.hashParent : view.folderPath);
      actions.push({ type: 'pushNew', noteId: note.id, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker });
    }
  }
  return actions;
}

export function holdBulkDeletes(actions: BookmarkAction[], linkedCount: number, source = 'Chrome'): { actions: BookmarkAction[]; pending: { noteId: string; chromeId: string; title: string }[]; warning?: string } {
  let next = actions.slice();
  const deletes = next.filter(action => action.type === 'deleteChrome');
  let pending: { noteId: string; chromeId: string; title: string }[] = [];
  if (deletes.length > 3) {
    pending = deletes.flatMap(action => action.type === 'deleteChrome' ? [{ noteId: action.noteId, chromeId: action.chromeId, title: action.title }] : []);
    next = next.filter(action => action.type !== 'deleteChrome');
  }
  const trashes = next.filter(action => action.type === 'trashNote');
  let warning: string | undefined;
  if (trashes.length > 3 && trashes.length * 2 > linkedCount) {
    next = next.filter(action => action.type !== 'trashNote');
    warning = `${source} listed fewer bookmarks, ${trashes.length} fewer than before. Dear kept those notes; check ${source}.`;
  }
  return { actions: next, pending, warning };
}
