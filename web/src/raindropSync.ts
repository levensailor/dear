// One Raindrop sync pass: read the stats, scan when something changed, plan with the bookmark planner, and apply.
// RaindropSync.swift follows the same steps on the Mac and iPhone.

import { bookmarkSnapshot, holdBulkDeletes, isFolderMarkerPath, planBookmarks, type BookmarkAction, type BookmarkLink, type BookmarkNote } from './bookmarks.ts';
import {
  collectionExtra, collectionNodeID, collectionPaths, composeRaindrop, fieldsOf, folderMarkerBody, parseRaindrop, raindropExtra, raindropNodes,
  raindropNoteID, raindropReconcileMs, trashCollection, unsortedCollection, withStamp, type Raindrop, type RaindropClient, type RaindropCollection,
  type RaindropFields, type RaindropStamp,
} from './raindrop.ts';

/** A note the sync may touch: anything under the Raindrop folder, and any note that carries a Raindrop stamp. */
export type SyncNote = { id: string; path: string; body: string; modified: number; trashed: boolean; editing: boolean };

export type SyncHost = {
  notes(): SyncNote[];
  /** Creates the note, or replaces its body and path. A trashed note saved outside the Trash is restored. */
  save(id: string, path: string, body: string): Promise<void>;
  trash(id: string): Promise<void>;
  uniquePath(folder: string, base: string): string;
  now(): number;
};

export type SyncState = { signature: string; digest: string; scannedAt: number };
export const freshState = (): SyncState => ({ signature: '', digest: '', scannedAt: 0 });

export type PendingDelete = { noteId: string; remoteId: string; title: string };
export type SyncResult = { state: SyncState; scanned: boolean; pending: PendingDelete[]; warning?: string; changes: number };

type Resolution = 'trash' | 'gone' | 'unknown';

/** Notes the sync looks at, sorted, so a change to any of them starts a scan. */
export function localDigest(notes: readonly SyncNote[]): string {
  return notes.map(note => `${note.id}|${note.modified}|${note.path}|${note.trashed ? 1 : 0}`).sort().join('\n');
}

const folderOf = (path: string) => path.split('/').slice(0, -1).join('/');
const fileBase = (title: string) => title.replace(/[\r\n]/g, ' ').replace(/[/\\:*?"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60).trim() || 'Untitled';
const under = (folder: string, root: string) => folder === root || folder.startsWith(`${root}/`);
const relative = (folder: string, root: string) => folder === root ? '' : folder.slice(root.length + 1);
const place = (root: string, folderPath: string) => folderPath ? `${root}/${folderPath}` : root;
const parentPath = (folderPath: string) => folderPath.split('/').slice(0, -1).join('/');
const lastPart = (folderPath: string) => folderPath.split('/').pop() ?? '';

/** The merge base for what a note shows, the same string the planner computes. */
export function noteHash(folderPath: string, fields: RaindropFields | undefined): string {
  if (!fields) return bookmarkSnapshot(lastPart(folderPath), '', parentPath(folderPath), collectionExtra);
  return bookmarkSnapshot(fields.title, fields.url, folderPath, raindropExtra(fields));
}

export async function syncRaindrop(input: {
  client: RaindropClient;
  host: SyncHost;
  root: string;
  state: SyncState;
  force?: boolean;
  /** Note ids whose Raindrop delete the person confirmed. */
  confirmed?: ReadonlySet<string>;
  /** Note ids whose Raindrop delete the person declined: they stay in Dear's Trash and stop syncing. */
  declined?: ReadonlySet<string>;
}): Promise<SyncResult> {
  const { client, host, root } = input;
  const signature = await client.stats();
  const before = host.notes();
  const now = host.now();
  const stale = now - input.state.scannedAt >= raindropReconcileMs;
  if (!input.force && !stale && signature === input.state.signature && localDigest(before) === input.state.digest && !input.confirmed?.size && !input.declined?.size) {
    return { state: input.state, scanned: false, pending: [], changes: 0 };
  }

  const collections = await client.collections();
  const drops = new Map((await client.all(0)).map(drop => [drop.id, drop]));
  const byCollection = new Map(collections.map(item => [item.id, item]));
  let writes = 0;
  let changes = 0;

  type Entry = { note: SyncNote; marker: boolean; fields?: RaindropFields; stamp?: RaindropStamp };
  const entries: Entry[] = before.map(note => {
    const marker = isFolderMarkerPath(note.path);
    const parsed = parseRaindrop(note.body);
    return { note, marker, fields: marker ? undefined : normalizeLocal(parsed.fields), stamp: parsed.stamp };
  });

  const saveBody = async (entry: Entry, path: string, body: string) => {
    if (path === entry.note.path && body === entry.note.body) return;
    await host.save(entry.note.id, path, body);
    entry.note = { ...entry.note, path, body, trashed: entry.note.trashed && path === entry.note.path };
    changes++;
  };
  const restamp = (entry: Entry, stamp: RaindropStamp | undefined) => {
    entry.stamp = stamp;
    return saveBody(entry, entry.note.path, withStamp(entry.note.body, stamp));
  };

  for (const id of input.declined ?? []) {
    const entry = entries.find(item => item.note.id === id);
    if (entry?.stamp && !entry.stamp.deleted) await restamp(entry, { ...entry.stamp, deleted: true });
  }

  // Ids the scan did not list: in Raindrop's Trash, gone, or (rarely) missed by paging.
  const missing = new Set<number>();
  for (const entry of entries) {
    const id = entry.stamp?.id;
    if (!id || entry.marker || (entry.note.trashed && entry.stamp?.deleted)) continue;
    const number = Number(id);
    if (Number.isInteger(number) && !drops.has(number)) missing.add(number);
  }
  const resolved = new Map<number, Resolution>();
  const trashed = new Map<number, Raindrop>();
  if (missing.size) {
    const inTrash = await client.all(trashCollection, 40, found => [...missing].every(id => found.some(drop => drop.id === id)));
    for (const drop of inTrash) if (missing.has(drop.id)) { resolved.set(drop.id, 'trash'); trashed.set(drop.id, drop); }
    let checks = 0;
    for (const id of missing) {
      if (resolved.has(id)) continue;
      if (checks++ >= 20) { resolved.set(id, 'unknown'); continue; }
      const drop = await client.raindrop(id);
      if (!drop) resolved.set(id, 'gone');
      else if (drop.collection === trashCollection) { resolved.set(id, 'trash'); trashed.set(id, drop); }
      else { drops.set(id, drop); }
    }
  }

  const excluded = new Set<string>();
  for (const entry of entries) {
    const stamp = entry.stamp;
    if (!stamp?.id || entry.note.trashed) continue;
    const folder = folderOf(entry.note.path);
    if (!under(folder, root)) {
      // Restored from the Trash outside the Raindrop folder: return it to its folder.
      const target = place(root, stamp.folder);
      await saveBody(entry, entry.marker ? `${target}/_folder.md` : host.uniquePath(target, fileBase(entry.fields?.title ?? 'Untitled')), entry.note.body);
    }
    if (entry.marker) {
      if (stamp.deleted && !byCollection.has(Number(stamp.id.slice(1)))) await restamp(entry, { ...stamp, id: '', deleted: undefined });
      else if (stamp.deleted) await restamp(entry, { ...stamp, deleted: undefined });
      continue;
    }
    const id = Number(stamp.id);
    const state = resolved.get(id);
    if (state === 'unknown') { excluded.add(entry.note.id); continue; }
    if (!stamp.deleted) continue;
    // Restored in Dear after Raindrop removed it: bring the raindrop back, or make a new one.
    if (drops.has(id)) await restamp(entry, { ...stamp, deleted: undefined });
    else if (state === 'trash') {
      const target = collectionPaths(collections).get(relative(folderOf(entry.note.path), root)) ?? unsortedCollection;
      await client.update(id, undefined, target);
      writes++;
      const drop = trashed.get(id);
      if (drop) drops.set(id, { ...drop, collection: target });
      await restamp(entry, { ...stamp, deleted: undefined });
    } else await restamp(entry, { ...stamp, id: '', deleted: undefined });
  }

  const planned = entries.filter(entry => !excluded.has(entry.note.id) && !(entry.note.trashed && (!entry.stamp?.id || entry.stamp.deleted)) && (entry.note.trashed || under(folderOf(entry.note.path), root)));
  const notes: BookmarkNote[] = planned.map(entry => ({
    id: entry.note.id,
    title: entry.marker ? '_folder' : entry.fields?.title ?? '',
    url: entry.fields?.url ?? '',
    parentPath: entry.note.trashed ? (entry.stamp?.folder ?? '') : relative(folderOf(entry.note.path), root),
    trashed: entry.note.trashed,
    modified: entry.note.modified,
    editing: entry.note.editing,
    marker: entry.marker,
    extra: entry.marker ? collectionExtra : entry.fields ? raindropExtra(entry.fields) : '',
  }));
  const links: BookmarkLink[] = planned.flatMap(entry => entry.stamp?.id ? [{ noteId: entry.note.id, chromeId: entry.stamp.id, baseHash: entry.stamp.base }] : []);
  const nodes = raindropNodes(collections, [...drops.values()]);
  const actions = planBookmarks({ nodes, notes, links, now });
  const confirmedDeletes = actions.filter(action => action.type === 'deleteChrome' && input.confirmed?.has(action.noteId));
  const declinedIDs = input.declined ?? new Set<string>();
  const held = holdBulkDeletes(actions.filter(action => !confirmedDeletes.includes(action) && !(action.type === 'deleteChrome' && declinedIDs.has(action.noteId))), links.length, 'Raindrop');
  const folders = collectionPaths(collections);
  const usedRemote = new Set(links.map(link => link.chromeId));
  const byNote = new Map(entries.map(entry => [entry.note.id, entry]));

  const ensure = async (folderPath: string) => {
    let path = '';
    for (const part of folderPath.split('/').filter(Boolean)) {
      const above = path;
      path = path ? `${path}/${part}` : part;
      if (folders.has(path)) continue;
      const parent = above ? folders.get(above) : undefined;
      if (above && parent === undefined) throw new Error(`Raindrop is missing the collection ${above}.`);
      const id = await client.createCollection(part, parent);
      writes++;
      folders.set(path, id);
      byCollection.set(id, { id, title: part, ...(parent !== undefined ? { parent } : {}) });
    }
  };

  const apply = async (action: BookmarkAction) => {
    switch (action.type) {
      case 'ensureFolder':
        await ensure(action.folderPath);
        return;
      case 'createNote': {
        const id = await raindropNoteID(action.chromeId);
        const existing = entries.find(entry => entry.note.id.toUpperCase() === id);
        const folder = place(root, action.folderPath);
        const drop = action.marker ? undefined : drops.get(Number(action.chromeId));
        if (!action.marker && !drop) return;
        const fields = drop ? fieldsOf(drop) : undefined;
        const stamp: RaindropStamp = { id: action.chromeId, base: noteHash(action.folderPath, fields), folder: action.folderPath };
        const body = fields ? composeRaindrop(fields, stamp) : folderMarkerBody(stamp);
        const path = existing && !existing.note.trashed && folderOf(existing.note.path) === folder ? existing.note.path
          : action.marker ? `${folder}/_folder.md` : host.uniquePath(folder, fileBase(action.title));
        if (existing) {
          if (existing.note.editing) return;
          await saveBody(existing, path, body);
          existing.stamp = stamp;
        } else {
          await host.save(id, path, body);
          changes++;
        }
        return;
      }
      case 'pull': {
        const entry = byNote.get(action.noteId);
        if (!entry) return;
        const drop = action.marker ? undefined : drops.get(Number(action.chromeId));
        if (!action.marker && !drop) return;
        const fields = drop ? fieldsOf(drop) : undefined;
        const stamp: RaindropStamp = { id: action.chromeId, base: noteHash(action.folderPath, fields), folder: action.folderPath };
        const folder = place(root, action.folderPath);
        const path = folderOf(entry.note.path) === folder ? entry.note.path : action.marker ? `${folder}/_folder.md` : host.uniquePath(folder, fileBase(action.title));
        await saveBody(entry, path, fields ? composeRaindrop(fields, stamp) : folderMarkerBody(stamp));
        entry.stamp = stamp;
        return;
      }
      case 'link': {
        const entry = byNote.get(action.noteId);
        if (!entry?.stamp) return;
        const folderPath = entry.note.trashed ? entry.stamp.folder : relative(folderOf(entry.note.path), root);
        if (entry.stamp.base === action.baseHash && entry.stamp.folder === folderPath && entry.stamp.id === action.chromeId) return;
        await restamp(entry, { ...entry.stamp, id: action.chromeId, base: action.baseHash, folder: folderPath });
        return;
      }
      case 'push': {
        const entry = byNote.get(action.noteId);
        if (!entry) return;
        if (action.marker) {
          const id = Number(action.chromeId.slice(1));
          const parent = parentPath(action.folderPath);
          const current = byCollection.get(id);
          const parentID = parent ? folders.get(parent) : undefined;
          const moved = parentID !== undefined && current?.parent !== parentID;
          await client.updateCollection(id, lastPart(action.folderPath), moved ? parentID : undefined);
          writes++;
          folders.set(action.folderPath, id);
        } else {
          const drop = drops.get(Number(action.chromeId));
          const remoteFolder = drop ? nodeFolder(drop, collections) : undefined;
          const target = remoteFolder === action.folderPath && drop ? drop.collection : collectionFor(action.folderPath, folders);
          await client.update(Number(action.chromeId), entry.fields, target);
          writes++;
        }
        await restamp(entry, { id: action.chromeId, base: noteHash(action.folderPath, entry.fields), folder: action.folderPath });
        return;
      }
      case 'pushNew': {
        const entry = byNote.get(action.noteId);
        if (!entry) return;
        let remoteID: string;
        if (action.marker) {
          const known = folders.get(action.folderPath);
          if (known !== undefined && !usedRemote.has(collectionNodeID(known))) remoteID = collectionNodeID(known);
          else {
            await ensure(parentPath(action.folderPath));
            const parent = parentPath(action.folderPath);
            const id = await client.createCollection(lastPart(action.folderPath), parent ? folders.get(parent) : undefined);
            writes++;
            folders.set(action.folderPath, id);
            remoteID = collectionNodeID(id);
          }
        } else {
          if (!entry.fields) return;
          const target = collectionFor(action.folderPath, folders);
          const match = (await client.existing(entry.fields.url)).find(id => !usedRemote.has(String(id)));
          if (match !== undefined) await client.update(match, entry.fields, target);
          remoteID = String(match ?? await client.create(entry.fields, target));
          writes++;
        }
        usedRemote.add(remoteID);
        await restamp(entry, { id: remoteID, base: noteHash(action.folderPath, entry.fields), folder: action.folderPath });
        return;
      }
      case 'deleteChrome': {
        const entry = byNote.get(action.noteId);
        if (action.chromeId.startsWith('c')) await client.removeCollection(Number(action.chromeId.slice(1)));
        else await client.trash(Number(action.chromeId));
        writes++;
        if (entry?.stamp) await restamp(entry, { ...entry.stamp, deleted: true });
        return;
      }
      case 'trashNote': {
        const entry = byNote.get(action.noteId);
        if (!entry) return;
        if (entry.stamp) {
          const folderPath = relative(folderOf(entry.note.path), root);
          await restamp(entry, { ...entry.stamp, folder: folderPath, deleted: true });
        }
        await host.trash(entry.note.id);
        entry.note = { ...entry.note, trashed: true };
        changes++;
        return;
      }
      case 'unlink': {
        const entry = byNote.get(action.noteId);
        if (entry?.stamp && !entry.stamp.deleted) await restamp(entry, { ...entry.stamp, deleted: true });
        return;
      }
      case 'conflictCopy': {
        const drop = drops.get(Number(action.chromeId));
        if (!drop) return;
        const fields = fieldsOf(drop);
        const title = `${fields.title} (conflict copy)`;
        await host.save(crypto.randomUUID().toUpperCase(), host.uniquePath(place(root, action.folderPath), fileBase(title)), composeRaindrop({ ...fields, title }));
        changes++;
        return;
      }
    }
  };

  for (const action of [...held.actions, ...confirmedDeletes]) await apply(action);
  const finalSignature = writes ? await client.stats() : signature;
  return {
    state: { signature: finalSignature, digest: localDigest(host.notes()), scannedAt: now },
    scanned: true,
    pending: held.pending.map(item => ({ noteId: item.noteId, remoteId: item.chromeId, title: item.title })),
    ...(held.warning ? { warning: held.warning } : {}),
    changes,
  };
}

/** A note's fields as the planner should compare them: the same cleanup a remote raindrop gets. */
function normalizeLocal(fields: RaindropFields): RaindropFields {
  return fieldsOf({ id: 0, collection: unsortedCollection, title: fields.title, link: fields.url, excerpt: fields.excerpt, note: fields.note, tags: fields.tags, highlights: fields.highlights });
}

function collectionFor(folderPath: string, folders: ReadonlyMap<string, number>): number {
  if (!folderPath) return unsortedCollection;
  const id = folders.get(folderPath);
  if (id === undefined) throw new Error(`Raindrop is missing the collection ${folderPath}.`);
  return id;
}

function nodeFolder(drop: Raindrop, collections: readonly RaindropCollection[]): string {
  for (const [path, id] of collectionPaths(collections)) if (id === drop.collection) return path;
  return '';
}
