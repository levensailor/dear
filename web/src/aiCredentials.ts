// AI provider keys for Optimize. This browser keeps a copy. The same keys also live in a private
// iCloud record so a key saved on the Mac, iPhone, or web app works on the others. They are never
// written into a note.

export const aiProviders = ['anthropic', 'openai', 'google', 'xai', 'cursor'] as const;
export type AIProvider = (typeof aiProviders)[number];
export type TokenSlot = { token: string; modified: number };
export type AICredentialBook = Partial<Record<AIProvider, TokenSlot>>;
type Jar = Pick<Storage, 'getItem' | 'setItem'>;

const storageKey = 'dear.ai-credentials';
const listeners = new Set<() => void>();
const tokenPattern = /^[\x21-\x7E]{1,4096}$/;

export function isAIProvider(value: string): value is AIProvider {
  return (aiProviders as readonly string[]).includes(value);
}

function browserJar(): Jar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

function slot(token: unknown, modified: unknown): TokenSlot | undefined {
  const value = typeof token === 'string' ? token.trim() : '';
  const when = typeof modified === 'number' && Number.isFinite(modified) && modified >= 0 ? modified : 0;
  if (!value && when <= 0) return;
  if (value && !tokenPattern.test(value)) return;
  return { token: value, modified: when };
}

export function aiCredentialBook(jar: Jar | null = browserJar()): AICredentialBook {
  const book: AICredentialBook = {};
  if (!jar) return book;
  try {
    const parsed = JSON.parse(jar.getItem(storageKey) ?? '') as Record<string, unknown>;
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return book;
    for (const provider of aiProviders) {
      const row = parsed[provider];
      if (!row || typeof row !== 'object') continue;
      const entry = slot((row as TokenSlot).token, (row as TokenSlot).modified);
      if (entry) book[provider] = entry;
    }
  } catch { /* an unreadable copy is treated as no keys */ }
  return book;
}

function write(book: AICredentialBook, jar: Jar | null = browserJar()) {
  const previous = jar?.getItem(storageKey);
  const next = JSON.stringify(book);
  if (previous === next) return;
  jar?.setItem(storageKey, next);
  listeners.forEach(listener => listener());
}

export function replaceAICredentialBook(book: AICredentialBook, jar: Jar | null = browserJar()) {
  write(book, jar);
}

export function subscribeAICredentials(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function savedAIKey(provider: AIProvider, jar: Jar | null = browserJar()): string {
  return aiCredentialBook(jar)[provider]?.token ?? '';
}

export function saveAIKey(provider: AIProvider, token: string, modified = Date.now(), jar: Jar | null = browserJar()) {
  const book = aiCredentialBook(jar);
  const value = token.trim();
  if (value && !tokenPattern.test(value)) throw new Error('That key is not valid.');
  book[provider] = { token: value, modified };
  write(book, jar);
}

export function parseAICredentialBook(payload: string): AICredentialBook {
  if (payload.length > 24_000) throw new Error('Oversized AI credentials');
  const value = JSON.parse(payload) as Record<string, unknown>;
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid AI credentials');
  const book: AICredentialBook = {};
  for (const provider of aiProviders) {
    if (value[provider] === undefined) continue;
    const row = value[provider];
    if (!row || typeof row !== 'object') throw new Error('Invalid AI credentials');
    const token = (row as { token?: unknown }).token;
    const modified = (row as { modified?: unknown }).modified;
    if (typeof token !== 'string' || typeof modified !== 'number' || !Number.isFinite(modified)) throw new Error('Invalid AI credentials');
    const when = Math.round(modified);
    if (when < 0 || when > 1e15) throw new Error('Invalid AI credentials');
    if (token !== '' && !tokenPattern.test(token)) throw new Error('Invalid AI credentials');
    if (!token && when <= 0) continue;
    book[provider] = { token, modified: when };
  }
  return book;
}

export function encodeAICredentialBook(book: AICredentialBook): string {
  const payload: AICredentialBook = {};
  for (const provider of aiProviders) {
    const slot = book[provider];
    if (slot) payload[provider] = { token: slot.token, modified: slot.modified };
  }
  return JSON.stringify(payload);
}
