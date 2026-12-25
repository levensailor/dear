import { catalogNote, noteFromFields, type Note } from './library.ts';
import { type Snapshot } from './cloud.ts';
import type { CloudCard, CloudConnection, CloudNode } from './cloudSchema.ts';
import { cleanLinkColor, cleanLinkWidth, cleanMarker, positioned } from './mindmap/model.ts';

type StoredNote = { id: string; path: string; body: string; modified: number; pinned: boolean; changeTag?: string; partial?: boolean };
/**
 * Version 3 carries mind map node records next to the cards; version 4 adds their position fields; version 5 adds
 * mind map connections. An older cache has a sync token that would not return those records again, so it is read
 * again from the start.
 */
const cacheVersion = 5;
type StoredLibrary = { v: typeof cacheVersion; token: string; notes: StoredNote[]; cards: CloudCard[]; nodes: CloudNode[]; connections: CloudConnection[] };

export type LibraryCache = {
  read(containerID: string, user: string): Promise<Snapshot | undefined>;
  write(containerID: string, user: string, snapshot: Snapshot): Promise<void>;
  forget(containerID: string, user?: string): Promise<void>;
  retain(containerID: string, user: string): Promise<void>;
};

const cacheKey = (containerID: string, user: string) => `${containerID}\0${user}`;

export function libraryOwner(identity: unknown): string | undefined {
  if (!identity || typeof identity !== 'object') return;
  const record = identity as { userRecordName?: unknown; user?: { recordName?: unknown } };
  const name = record.userRecordName ?? record.user?.recordName;
  return typeof name === 'string' && name ? name : undefined;
}

function pack(note: Note): StoredNote | undefined {
  if (!note.id || typeof note.path !== 'string' || !Number.isFinite(note.modified)) return;
  return {
    id: note.id, path: note.path, body: note.partial ? '' : note.body, modified: note.modified, pinned: note.pinned,
    ...(note.changeTag ? { changeTag: note.changeTag } : {}), ...(note.partial ? { partial: true } : {}),
  };
}

function unpack(note: StoredNote): Note | undefined {
  if (!note || typeof note.id !== 'string' || !note.id || typeof note.path !== 'string' || !Number.isFinite(note.modified)) return;
  return note.partial
    ? catalogNote(note.id, note.path, note.modified, note.pinned === true, note.changeTag)
    : typeof note.body === 'string' ? noteFromFields(note.id, note.path, note.body, note.modified, note.pinned === true, note.changeTag) : undefined;
}

/** Card records ride along with the notes, because a cached sync token only brings later changes. */
function unpackCard(value: unknown): CloudCard | undefined {
  if (!value || typeof value !== 'object') return;
  const card = value as Partial<CloudCard>;
  const text = (item: unknown) => typeof item === 'string' ? item : undefined;
  const number = (item: unknown) => typeof item === 'number' && Number.isFinite(item) ? item : undefined;
  const id = text(card.id), board = text(card.board), lane = text(card.lane), rank = text(card.rank), title = text(card.title), body = text(card.text);
  const rev = number(card.rev), trashed = number(card.trashed), modified = number(card.modified);
  if (!id || board === undefined || !lane || rank === undefined || title === undefined || body === undefined || rev === undefined || trashed === undefined || modified === undefined) return;
  return { id, board, lane, rank, title, text: body, rev, trashed, modified, ...(text(card.tag) ? { tag: card.tag } : {}) };
}

function unpackNode(value: unknown): CloudNode | undefined {
  if (!value || typeof value !== 'object') return;
  const node = value as Partial<CloudNode>;
  const text = (item: unknown) => typeof item === 'string' ? item : undefined;
  const number = (item: unknown) => typeof item === 'number' && Number.isFinite(item) ? item : undefined;
  const id = text(node.id), board = text(node.board), parent = text(node.parent), rank = text(node.rank), title = text(node.title), color = text(node.color);
  const rev = number(node.rev), trashed = number(node.trashed), modified = number(node.modified);
  if (!id || !board || parent === undefined || rank === undefined || title === undefined || color === undefined || typeof node.collapsed !== 'boolean' || rev === undefined || trashed === undefined || modified === undefined) return;
  const placed = positioned({ id, board, parent, rank, title, collapsed: node.collapsed, color, rev, trashed, modified }, number(node.dx) ?? 0, number(node.dy) ?? 0, node.floating === true);
  return { ...placed, ...(text(node.tag) ? { tag: node.tag } : {}) };
}

function unpackConnection(value: unknown): CloudConnection | undefined {
  if (!value || typeof value !== 'object') return;
  const link = value as Partial<CloudConnection>;
  const text = (item: unknown) => typeof item === 'string' ? item : undefined;
  const number = (item: unknown) => typeof item === 'number' && Number.isFinite(item) ? item : undefined;
  const id = text(link.id), board = text(link.board), from = text(link.from), to = text(link.to), title = text(link.title);
  const rev = number(link.rev), trashed = number(link.trashed), modified = number(link.modified);
  if (!id || !board || !from || !to || title === undefined || rev === undefined || trashed === undefined || modified === undefined) return;
  return {
    id, board, from, to, title, curveX: number(link.curveX) ?? 0, curveY: number(link.curveY) ?? 0,
    startMarker: cleanMarker(text(link.startMarker) ?? '', 'none'), endMarker: cleanMarker(text(link.endMarker) ?? '', 'arrow'),
    width: cleanLinkWidth(number(link.width) ?? NaN), dashed: link.dashed !== false, color: cleanLinkColor(text(link.color) ?? ''),
    rev, trashed, modified, ...(text(link.tag) ? { tag: link.tag } : {}),
  };
}

export function encodeLibrary(snapshot: Snapshot): string | undefined {
  if (!snapshot.complete || !snapshot.token) return;
  const notes: StoredNote[] = [];
  for (const note of snapshot.notes.values()) {
    const stored = pack(note);
    if (stored) notes.push(stored);
  }
  return JSON.stringify({
    v: cacheVersion, token: snapshot.token, notes, cards: [...(snapshot.cards?.values() ?? [])], nodes: [...(snapshot.nodes?.values() ?? [])],
    connections: [...(snapshot.connections?.values() ?? [])],
  } satisfies StoredLibrary);
}

export function decodeLibrary(raw: string): Snapshot | undefined {
  try {
    const parsed = JSON.parse(raw) as StoredLibrary;
    if (parsed?.v !== cacheVersion || typeof parsed.token !== 'string' || !parsed.token || !Array.isArray(parsed.notes)) return;
    const notes = new Map<string, Note>();
    for (const stored of parsed.notes) {
      const note = unpack(stored);
      if (note) notes.set(note.id, note);
    }
    const cards = new Map<string, CloudCard>();
    for (const card of Array.isArray(parsed.cards) ? parsed.cards : []) {
      const restored = unpackCard(card);
      if (restored) cards.set(restored.id, restored);
    }
    const nodes = new Map<string, CloudNode>();
    for (const node of Array.isArray(parsed.nodes) ? parsed.nodes : []) {
      const restored = unpackNode(node);
      if (restored) nodes.set(restored.id, restored);
    }
    const connections = new Map<string, CloudConnection>();
    for (const link of Array.isArray(parsed.connections) ? parsed.connections : []) {
      const restored = unpackConnection(link);
      if (restored) connections.set(restored.id, restored);
    }
    return { notes, cards, nodes, connections, token: parsed.token, complete: true };
  } catch { return; }
}

export function memoryLibraryCache(): LibraryCache {
  const jar = new Map<string, string>();
  const matches = (containerID: string, key: string) => key.startsWith(`${containerID}\0`);
  return {
    async read(containerID, user) {
      const raw = jar.get(cacheKey(containerID, user));
      return raw ? decodeLibrary(raw) : undefined;
    },
    async write(containerID, user, snapshot) {
      const raw = encodeLibrary(snapshot);
      if (raw) jar.set(cacheKey(containerID, user), raw);
    },
    async forget(containerID, user) {
      if (user) { jar.delete(cacheKey(containerID, user)); return; }
      for (const key of [...jar.keys()]) if (matches(containerID, key)) jar.delete(key);
    },
    async retain(containerID, user) {
      const keep = cacheKey(containerID, user);
      for (const key of [...jar.keys()]) if (matches(containerID, key) && key !== keep) jar.delete(key);
    },
  };
}

function request<T>(db: IDBDatabase, mode: IDBTransactionMode, run: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    const tx = db.transaction('libraries', mode);
    const query = run(tx.objectStore('libraries'));
    query.onsuccess = () => resolve(query.result);
    query.onerror = () => reject(query.error);
  });
}

async function openLibraryDB(): Promise<IDBDatabase | undefined> {
  if (typeof indexedDB === 'undefined') return;
  return new Promise((resolve, reject) => {
    const open = indexedDB.open('dear-notes', 1);
    open.onupgradeneeded = () => {
      if (!open.result.objectStoreNames.contains('libraries')) open.result.createObjectStore('libraries');
    };
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => reject(open.error);
  });
}

export function browserLibraryCache(): LibraryCache {
  let opening: Promise<IDBDatabase | undefined> | undefined;
  const db = () => { opening ??= openLibraryDB().catch(() => undefined); return opening; };
  return {
    async read(containerID, user) {
      try {
        const database = await db();
        if (!database) return;
        const raw = await request<string | undefined>(database, 'readonly', store => store.get(cacheKey(containerID, user)));
        return typeof raw === 'string' ? decodeLibrary(raw) : undefined;
      } catch { return; }
    },
    async write(containerID, user, snapshot) {
      try {
        const raw = encodeLibrary(snapshot);
        const database = raw ? await db() : undefined;
        if (!database || !raw) return;
        await request(database, 'readwrite', store => store.put(raw, cacheKey(containerID, user)));
      } catch { /* private mode keeps the library for this tab */ }
    },
    async forget(containerID, user) {
      try {
        const database = await db();
        if (!database) return;
        if (user) {
          await request(database, 'readwrite', store => store.delete(cacheKey(containerID, user)));
          return;
        }
        const keys = await request<IDBValidKey[]>(database, 'readonly', store => store.getAllKeys());
        const prefix = `${containerID}\0`;
        await Promise.all(keys.filter(key => typeof key === 'string' && key.startsWith(prefix)).map(key => request(database, 'readwrite', store => store.delete(key))));
      } catch { /* already gone */ }
    },
    async retain(containerID, user) {
      try {
        const database = await db();
        if (!database) return;
        const keys = await request<IDBValidKey[]>(database, 'readonly', store => store.getAllKeys());
        const prefix = `${containerID}\0`;
        const keep = cacheKey(containerID, user);
        await Promise.all(keys.filter(key => typeof key === 'string' && key.startsWith(prefix) && key !== keep).map(key => request(database, 'readwrite', store => store.delete(key))));
      } catch { /* leave the current library in place */ }
    },
  };
}
