// Copies stay in this browser. They are not written into a note or synced.

const storageKey = 'dear.clipboard';
export const clipboardLimit = 40;

export type Clip = { id: string; text: string; at: number };

type Jar = { getItem(key: string): string | null; setItem(key: string, value: string): void };

function jar(): Jar | null {
  try { return globalThis.localStorage ?? null; } catch { return null; }
}

export function loadClips(store: Jar | null = jar()): Clip[] {
  if (!store) return [];
  try {
    const parsed = JSON.parse(store.getItem(storageKey) ?? '[]') as Clip[];
    if (!Array.isArray(parsed)) return [];
    return parsed.filter(item => item && typeof item.text === 'string' && item.text.trim()).slice(0, clipboardLimit);
  } catch {
    return [];
  }
}

function write(items: Clip[], store: Jar | null): Clip[] {
  const next = items.slice(0, clipboardLimit);
  try { store?.setItem(storageKey, JSON.stringify(next)); } catch { /* private mode */ }
  return next;
}

/** Newest first. A repeat of an existing copy moves it to the front. */
export function rememberClip(text: string, now = Date.now(), store: Jar | null = jar()): Clip[] {
  const stored = text.slice(0, 50_000);
  if (!stored.trim()) return loadClips(store);
  const items = loadClips(store).filter(item => item.text !== stored);
  return write([{ id: crypto.randomUUID(), text: stored, at: now }, ...items], store);
}

export function removeClip(id: string, store: Jar | null = jar()): Clip[] {
  return write(loadClips(store).filter(item => item.id !== id), store);
}

export function clearClips(store: Jar | null = jar()): Clip[] {
  return write([], store);
}

export async function clipboardPermission(): Promise<'granted' | 'prompt' | 'denied' | 'unknown'> {
  try {
    const status = await navigator.permissions.query({ name: 'clipboard-read' as PermissionName });
    if (status.state === 'granted' || status.state === 'prompt' || status.state === 'denied') return status.state;
  } catch { /* Safari does not name this permission. */ }
  return 'unknown';
}
