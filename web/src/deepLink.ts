type Jar = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>;

const pendingKey = 'dear.pendingOpen';
/** A note id as CloudKit names records: a UUID on every client, compared without case. */
const noteIDPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * `?open=<id>`, the web twin of `dear://v1/open?id=<id>` on the Mac and iPhone. Kept until the person has signed in,
 * like `?add=<id>`. A link with an id that is not a note id is ignored and clears any older request.
 */
export function takeOpenRequest(search: string, storage: Jar | undefined): string | undefined {
  const params = new URLSearchParams(search);
  if (params.has('open')) {
    const requested = (params.get('open') ?? '').trim();
    if (!noteIDPattern.test(requested)) {
      clearOpenRequest(storage);
      return undefined;
    }
    try { storage?.setItem(pendingKey, requested); } catch { /* private mode keeps it for this load */ }
    return requested;
  }
  try {
    const stored = storage?.getItem(pendingKey) ?? '';
    return noteIDPattern.test(stored) ? stored : undefined;
  } catch { return undefined; }
}

export function clearOpenRequest(storage: Pick<Storage, 'removeItem'> | undefined) {
  try { storage?.removeItem(pendingKey); } catch { /* nothing stored */ }
}

/** The library's id for the requested note. The Mac writes ids in upper case; a link may not. */
export function findLinkedNote(ids: readonly string[], requested: string): string | undefined {
  const wanted = requested.toLowerCase();
  return ids.find(id => id.toLowerCase() === wanted);
}
