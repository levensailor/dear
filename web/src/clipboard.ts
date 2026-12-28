// The last 40 copies. Text always syncs. An image syncs when the shared record still fits.

const storageKey = 'dear.clipboard';
export const clipboardLimit = 40;
export const clipboardPayloadLimit = 700_000;
const textCap = 50_000;
const imageCap = 500_000;
const tombstoneWindow = 30 * 86_400_000;
const imagePattern = /^data:image\/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/]+=*$/;
const idPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type Clip = { id: string; text: string; at: number; image?: string };
export type Tombstone = { id: string; at: number };
export type ClipboardBook = { items: Clip[]; removed: Tombstone[]; cleared: number };

type Jar = { getItem(key: string): string | null; setItem(key: string, value: string): void };
type WireItem = { id: string; text: string; at: number; image?: string };

const listeners = new Set<() => void>();

function jar(): Jar | null {
  try { return globalThis.localStorage ?? null; } catch { return null; }
}

function cleanImage(value: unknown): string | undefined {
  if (typeof value !== 'string' || !imagePattern.test(value) || value.length > imageCap) return;
  return value;
}

function cleanClip(value: unknown): Clip | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as { id?: unknown; text?: unknown; at?: unknown; image?: unknown };
  if (typeof row.id !== 'string' || !idPattern.test(row.id)) return;
  if (typeof row.text !== 'string' || typeof row.at !== 'number' || !Number.isFinite(row.at)) return;
  const at = Math.round(row.at);
  if (at <= 0 || at > 1e15) return;
  const text = row.text.slice(0, textCap);
  const image = cleanImage(row.image);
  if (!text.trim() && !image) return;
  return image ? { id: row.id, text, at, image } : { id: row.id, text, at };
}

function cleanTomb(value: unknown, cleared: number): Tombstone | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as { id?: unknown; at?: unknown };
  if (typeof row.id !== 'string' || !idPattern.test(row.id) || typeof row.at !== 'number' || !Number.isFinite(row.at)) return;
  const at = Math.round(row.at);
  if (at <= cleared || at > 1e15) return;
  return { id: row.id, at };
}

export function emptyClipboardBook(): ClipboardBook {
  return { items: [], removed: [], cleared: 0 };
}

export function loadBook(store: Jar | null = jar()): ClipboardBook {
  if (!store) return emptyClipboardBook();
  try {
    const parsed = JSON.parse(store.getItem(storageKey) ?? '[]') as unknown;
    if (Array.isArray(parsed)) return { items: parsed.map(cleanClip).filter((item): item is Clip => !!item).slice(0, clipboardLimit), removed: [], cleared: 0 };
    if (!parsed || typeof parsed !== 'object') return emptyClipboardBook();
    const row = parsed as { items?: unknown; removed?: unknown; cleared?: unknown };
    const cleared = typeof row.cleared === 'number' && Number.isFinite(row.cleared) ? Math.max(0, Math.round(row.cleared)) : 0;
    const items = Array.isArray(row.items) ? row.items.map(cleanClip).filter((item): item is Clip => !!item && item.at > cleared).slice(0, clipboardLimit) : [];
    const removed = Array.isArray(row.removed) ? row.removed.map(item => cleanTomb(item, cleared)).filter((item): item is Tombstone => !!item).slice(0, 200) : [];
    return { items, removed, cleared };
  } catch {
    return emptyClipboardBook();
  }
}

export function loadClips(store: Jar | null = jar()): Clip[] {
  return loadBook(store).items;
}

function persist(book: ClipboardBook, store: Jar | null): ClipboardBook {
  const next = JSON.stringify(book);
  try {
    if (store && store.getItem(storageKey) !== next) store.setItem(storageKey, next);
  } catch { /* private mode */ }
  return book;
}

function writeBook(book: ClipboardBook, store: Jar | null): ClipboardBook {
  const saved = persist(book, store);
  listeners.forEach(listener => listener());
  return saved;
}

export function subscribeClipboard(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function replaceClipboardBook(book: ClipboardBook, store: Jar | null = jar()): Clip[] {
  return writeBook({
    items: book.items.map(cleanClip).filter((item): item is Clip => !!item).slice(0, clipboardLimit),
    removed: book.removed.slice(0, 200),
    cleared: book.cleared,
  }, store).items;
}

/** Newest first. A repeat of an existing copy moves it to the front without a new id. */
export function rememberClip(text: string, now = Date.now(), store: Jar | null = jar(), image?: string): Clip[] {
  const stored = text.slice(0, textCap);
  const picture = cleanImage(image);
  if (!stored.trim() && !picture) return loadClips(store);
  const book = loadBook(store);
  const at = Math.round(now);
  const match = book.items.find(item => item.text === stored && (item.image ?? '') === (picture ?? ''));
  if (match && book.items[0]?.id === match.id) return book.items;
  const next: Clip = match
    ? { ...match, at }
    : { id: crypto.randomUUID(), text: stored, at, ...(picture ? { image: picture } : {}) };
  book.items = [next, ...book.items.filter(item => item !== match && !(item.text === stored && (item.image ?? '') === (picture ?? '')))].slice(0, clipboardLimit);
  return writeBook(book, store).items;
}

export function removeClip(id: string, store: Jar | null = jar(), now = Date.now()): Clip[] {
  const book = loadBook(store);
  if (!book.items.some(item => item.id === id)) return book.items;
  book.items = book.items.filter(item => item.id !== id);
  book.removed = [{ id, at: Math.round(now) }, ...book.removed.filter(item => item.id !== id)].slice(0, 200);
  return writeBook(book, store).items;
}

export function clearClips(store: Jar | null = jar(), now = Date.now()): Clip[] {
  const book = loadBook(store);
  return writeBook({ items: [], removed: [], cleared: Math.max(book.cleared, Math.round(now)) }, store).items;
}

function sameClip(a: Clip, b: Clip): boolean {
  return a.id === b.id && a.text === b.text && a.at === b.at && (a.image ?? '') === (b.image ?? '');
}

function sameBook(a: ClipboardBook, b: ClipboardBook): boolean {
  return a.cleared === b.cleared
    && a.items.length === b.items.length
    && a.removed.length === b.removed.length
    && a.items.every((item, index) => sameClip(item, b.items[index]))
    && a.removed.every((item, index) => item.id === b.removed[index].id && item.at === b.removed[index].at);
}

function prefer(newer: Clip, older: Clip): Clip {
  return { ...newer, image: newer.image ?? older.image, at: Math.max(newer.at, older.at) };
}

export function encodeClipboard(book: ClipboardBook): string {
  const items: WireItem[] = book.items.map(item => {
    const row: WireItem = { id: item.id, text: item.text, at: item.at };
    if (item.image) row.image = item.image;
    return row;
  });
  const payload: { items: WireItem[]; removed?: Tombstone[]; cleared?: number } = { items };
  if (book.removed.length) payload.removed = book.removed.map(item => ({ id: item.id, at: item.at }));
  if (book.cleared > 0) payload.cleared = book.cleared;
  return JSON.stringify(payload);
}

/** Drops images, then the oldest copies, until the shared record fits. */
export function fitClipboard(book: ClipboardBook): ClipboardBook {
  let items = book.items.map(item => ({ id: item.id, text: item.text, at: item.at }));
  const packed = (rows: Clip[]) => encodeClipboard({ items: rows, removed: book.removed, cleared: book.cleared });
  while (items.length && packed(items).length > clipboardPayloadLimit) items.pop();
  for (const source of book.items) {
    if (!source.image) continue;
    const next = items.map(item => item.id === source.id ? { ...item, image: source.image } : item);
    if (packed(next).length <= clipboardPayloadLimit) items = next;
  }
  return { items, removed: book.removed, cleared: book.cleared };
}

export function parseClipboard(payload: string): ClipboardBook {
  if (payload.length > clipboardPayloadLimit) throw new Error('Oversized clipboard');
  const value = JSON.parse(payload) as { items?: unknown; removed?: unknown; cleared?: unknown };
  if (!value || typeof value !== 'object' || Array.isArray(value) || !Array.isArray(value.items)) throw new Error('Invalid clipboard');
  const cleared = typeof value.cleared === 'number' && Number.isFinite(value.cleared) ? Math.max(0, Math.round(value.cleared)) : 0;
  if (value.items.length > clipboardLimit || (Array.isArray(value.removed) && value.removed.length > 200)) throw new Error('Invalid clipboard');
  const items = value.items.map(cleanClip).filter((item): item is Clip => !!item && item.at > cleared);
  const removed = Array.isArray(value.removed) ? value.removed.map(item => cleanTomb(item, cleared)).filter((item): item is Tombstone => !!item) : [];
  return { items, removed, cleared };
}

function collect(local: ClipboardBook, remote: ClipboardBook | undefined, now: number): ClipboardBook {
  const cleared = Math.max(local.cleared, remote?.cleared ?? 0);
  const tombs = new Map<string, number>();
  for (const row of [...local.removed, ...(remote?.removed ?? [])]) {
    if (!idPattern.test(row.id) || row.at <= cleared || now - row.at > tombstoneWindow) continue;
    tombs.set(row.id, Math.max(tombs.get(row.id) ?? 0, row.at));
  }
  const byID = new Map<string, Clip>();
  for (const item of [...(remote?.items ?? []), ...local.items]) {
    const clean = cleanClip(item);
    if (!clean || clean.at <= cleared) continue;
    const tomb = tombs.get(clean.id);
    if (tomb !== undefined && tomb >= clean.at) continue;
    const previous = byID.get(clean.id);
    byID.set(clean.id, previous ? prefer(clean.at >= previous.at ? clean : previous, clean.at >= previous.at ? previous : clean) : clean);
  }
  const ordered = [...byID.values()].sort((a, b) => b.at - a.at || a.id.localeCompare(b.id));
  const byText = new Map<string, Clip>();
  const pictures: Clip[] = [];
  const seenPictures = new Set<string>();
  for (const item of ordered) {
    if (item.text.trim()) {
      const previous = byText.get(item.text);
      if (!previous) byText.set(item.text, item);
      else if (!previous.image && item.image) byText.set(item.text, { ...previous, image: item.image });
      continue;
    }
    if (item.image && !seenPictures.has(item.image)) {
      seenPictures.add(item.image);
      pictures.push(item);
    }
  }
  const items = [...byText.values(), ...pictures].sort((a, b) => b.at - a.at || a.id.localeCompare(b.id)).slice(0, clipboardLimit);
  const removed = [...tombs.entries()].map(([id, at]) => ({ id, at })).sort((a, b) => b.at - a.at).slice(0, 200);
  return { items, removed, cleared };
}

export function mergeClipboard(local: ClipboardBook, remote: ClipboardBook | undefined, now: number): { book: ClipboardBook; writeLocal: boolean; writeRemote: boolean } {
  const book = collect(local, remote, now);
  const published = remote ? collect(remote, undefined, now) : emptyClipboardBook();
  const writeRemote = !sameBook(fitClipboard(book), fitClipboard(published));
  return { book, writeLocal: !sameBook(book, local), writeRemote };
}

function blobToDataURL(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result ?? ''));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}

export async function readClipboard(): Promise<{ text: string; image?: string }> {
  const text = await navigator.clipboard.readText();
  let image: string | undefined;
  try {
    const items = await navigator.clipboard.read();
    for (const item of items) {
      const type = item.types.find(entry => entry.startsWith('image/'));
      if (!type) continue;
      const blob = await item.getType(type);
      if (blob.size > 1_500_000) continue;
      const url = await blobToDataURL(blob);
      image = cleanImage(url);
      break;
    }
  } catch { /* a text copy still counts */ }
  return { text, image };
}

export async function copyStoredClip(clip: Clip): Promise<void> {
  if (!clip.image) {
    await navigator.clipboard.writeText(clip.text);
    return;
  }
  try {
    const blob = await (await fetch(clip.image)).blob();
    const type = blob.type || 'image/png';
    const parts: Record<string, Blob> = { [type]: blob };
    if (clip.text) parts['text/plain'] = new Blob([clip.text], { type: 'text/plain' });
    await navigator.clipboard.write([new ClipboardItem(parts)]);
  } catch (error) {
    if (clip.text) {
      await navigator.clipboard.writeText(clip.text);
      return;
    }
    throw error;
  }
}

export async function clipboardPermission(): Promise<'granted' | 'prompt' | 'denied' | 'unknown'> {
  try {
    const status = await navigator.permissions.query({ name: 'clipboard-read' as PermissionName });
    if (status.state === 'granted' || status.state === 'prompt' || status.state === 'denied') return status.state;
  } catch { /* Safari does not name this permission. */ }
  return 'unknown';
}
