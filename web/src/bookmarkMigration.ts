import { bookmarkSnapshot, isFolderMarkerPath, parseBookmark } from './bookmarks.ts';
import {
  collectionPaths,
  composeRaindrop,
  hasRaindropStamp,
  normalizeFields,
  parseRaindrop,
  raindropExtra,
  unsortedCollection,
  type RaindropClient,
  type RaindropFields,
} from './raindrop.ts';
import type { SyncHost, SyncNote } from './raindropSync.ts';

export const retiredBookmarksNoticeKey = 'dear.bookmarks.retiredNoticeDismissed';
export const bookmarksMigrationDoneKey = 'dear.bookmarks.migrationDone';

export type LegacyBookmarkNote = {
  id: string;
  path: string;
  body: string;
  folder: string;
  title: string;
  url: string;
};

export type MigrationResult = {
  imported: number;
  skipped: number;
  collectionsCreated: number;
};

const folderOf = (path: string): string => {
  const slash = path.lastIndexOf('/');
  return slash < 0 ? '' : path.slice(0, slash);
};

const relativeFolder = (folder: string, root: string): string => {
  if (folder === root) return '';
  const prefix = `${root}/`;
  return folder.startsWith(prefix) ? folder.slice(prefix.length) : '';
};

const baseNameOf = (path: string): string => {
  const slash = path.lastIndexOf('/');
  const file = slash < 0 ? path : path.slice(slash + 1);
  return file.toLowerCase().endsWith('.md') ? file.slice(0, -3) : file;
};

const isHttpUrl = (value: string): boolean => {
  try {
    const parsed = new URL(value);
    return parsed.protocol === 'http:' || parsed.protocol === 'https:';
  } catch {
    return false;
  }
};

const dedupeKey = (url: string, collection: number): string => `${collection}\0${url.trim().toLowerCase()}`;

/** Finds non-trashed notes under `legacyRoot` that have a valid http(s) URL and are not yet linked to Raindrop. */
export function legacyBookmarkNotes(notes: SyncNote[], legacyRoot = 'Bookmarks'): LegacyBookmarkNote[] {
  const found: LegacyBookmarkNote[] = [];
  for (const note of notes) {
    if (note.trashed || isFolderMarkerPath(note.path)) continue;
    const folder = folderOf(note.path);
    if (folder !== legacyRoot && !folder.startsWith(`${legacyRoot}/`)) continue;
    if (hasRaindropStamp(note.body)) continue;
    const parsed = parseBookmark(note.body);
    const url = parsed.url.trim();
    if (!isHttpUrl(url)) continue;
    const title = parsed.title.trim() || url;
    found.push({ id: note.id, path: note.path, body: note.body, folder, title, url });
  }
  return found;
}

/**
 * Batch-imports legacy Chrome Bookmarks notes into Raindrop (at most 100 per request, throttled),
 * preserving the folder hierarchy as collections and linking each note to its new raindrop
 * so re-running creates no duplicates.
 */
export async function importLegacyBookmarks(options: {
  client: Pick<RaindropClient, 'collections' | 'createCollection' | 'all' | 'createBatch'>;
  host: Pick<SyncHost, 'notes' | 'save' | 'uniquePath'>;
  legacyRoot?: string;
  raindropRoot?: string;
}): Promise<MigrationResult> {
  const legacyRoot = options.legacyRoot ?? 'Bookmarks';
  const raindropRoot = options.raindropRoot ?? 'Raindrop';
  const allNotes = options.host.notes();
  const candidates = legacyBookmarkNotes(allNotes, legacyRoot);
  if (!candidates.length) return { imported: 0, skipped: 0, collectionsCreated: 0 };

  const existingCollections = await options.client.collections();
  const paths = collectionPaths(existingCollections);
  const pathToId = new Map<string, number>();
  for (const [path, id] of paths) {
    pathToId.set(path.toLowerCase(), id);
  }

  const neededPaths = new Set<string>();
  for (const note of candidates) {
    const rel = relativeFolder(note.folder, legacyRoot);
    if (!rel) continue;
    let current = '';
    for (const part of rel.split('/').filter(Boolean)) {
      current = current ? `${current}/${part}` : part;
      neededPaths.add(current);
    }
  }
  const sortedPaths = [...neededPaths].sort((a, b) => {
    const da = a.split('/').length;
    const db = b.split('/').length;
    return da !== db ? da - db : a.localeCompare(b, undefined, { sensitivity: 'base' });
  });

  let collectionsCreated = 0;
  for (const relPath of sortedPaths) {
    if (pathToId.has(relPath.toLowerCase())) continue;
    const parts = relPath.split('/');
    const name = parts[parts.length - 1];
    const parentRel = parts.slice(0, -1).join('/');
    const parentId = parentRel ? pathToId.get(parentRel.toLowerCase()) : undefined;
    const newId = await options.client.createCollection(name, parentId);
    pathToId.set(relPath.toLowerCase(), newId);
    collectionsCreated += 1;
  }

  const existingItems = await options.client.all(0);
  const existingByKey = new Map<string, number>();
  for (const item of existingItems) {
    const key = dedupeKey(item.link, item.collection);
    if (!existingByKey.has(key)) existingByKey.set(key, item.id);
  }

  const linkedIds = new Set<string>();
  for (const note of allNotes) {
    if (note.trashed) continue;
    const stamp = parseRaindrop(note.body).stamp;
    if (stamp) linkedIds.add(stamp.id);
  }

  const toCreate: { note: LegacyBookmarkNote; relFolder: string; collectionId: number; fields: RaindropFields }[] = [];
  const toLinkExisting: { note: LegacyBookmarkNote; relFolder: string; raindropId: number; fields: RaindropFields }[] = [];
  let skipped = 0;

  for (const note of candidates) {
    const rel = relativeFolder(note.folder, legacyRoot);
    const collectionId = rel ? (pathToId.get(rel.toLowerCase()) ?? unsortedCollection) : unsortedCollection;
    const fields: RaindropFields = { title: note.title, url: note.url, excerpt: '', note: '', tags: [], highlights: [] };
    const key = dedupeKey(fields.url, collectionId);
    const existingId = existingByKey.get(key);
    if (existingId !== undefined) {
      if (linkedIds.has(String(existingId))) {
        skipped += 1;
      } else {
        linkedIds.add(String(existingId));
        toLinkExisting.push({ note, relFolder: rel, raindropId: existingId, fields });
      }
    } else {
      toCreate.push({ note, relFolder: rel, collectionId, fields });
    }
  }

  const createdIds = await options.client.createBatch(toCreate.map(entry => ({ fields: entry.fields, collection: entry.collectionId })));
  let imported = 0;

  const linkNote = async (note: LegacyBookmarkNote, relFolder: string, raindropId: number, fields: RaindropFields) => {
    const targetFolder = relFolder ? `${raindropRoot}/${relFolder}` : raindropRoot;
    const clean = normalizeFields(fields);
    const base = bookmarkSnapshot(clean.title, clean.url, relFolder, raindropExtra(clean));
    const body = composeRaindrop(clean, { id: String(raindropId), base, folder: relFolder });
    const targetPath = options.host.uniquePath(targetFolder, baseNameOf(note.path));
    await options.host.save(note.id, targetPath, body);
  };

  for (let i = 0; i < toCreate.length; i += 1) {
    const entry = toCreate[i];
    await linkNote(entry.note, entry.relFolder, createdIds[i], entry.fields);
    imported += 1;
  }
  for (const entry of toLinkExisting) {
    await linkNote(entry.note, entry.relFolder, entry.raindropId, entry.fields);
    skipped += 1;
  }

  return { imported, skipped, collectionsCreated };
}
