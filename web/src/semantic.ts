import { splitFrontMatter } from './frontMatter.ts';
import type { Note } from './library.ts';

export const SEMANTIC_MODEL_ID = 'Xenova/all-MiniLM-L6-v2';
export const SEMANTIC_MODEL_SIZE = '~23 MB';
export const SEARCH_THRESHOLD = 0.25;
export const RELATED_THRESHOLD = 0.35;
export const DUPLICATE_THRESHOLD = 0.85;

const ENABLED_KEY = 'dear-semantic-enabled';
const EXCLUDED_TOP_FOLDERS = new Set(['_Trash', 'Songs', 'Lightr', 'Inspiration', 'House']);
const EXCLUDED_KINDS = new Set(['song', 'lightr', 'inspiration', 'house', 'kanban', 'mindmap']);
const MAX_TEXT_CHARS = 2000;

export type SemanticEntry = {
  id: string;
  hash: string;
  model: string;
  vector: number[];
};

export type SemanticMatch = {
  note: Note;
  score: number;
};

export type Embedder = {
  readonly modelId: string;
  embed(text: string): Promise<number[]>;
};

export type SemanticStorage = {
  load(): Promise<SemanticEntry[]>;
  save(entries: SemanticEntry[]): Promise<void>;
  clear(): Promise<void>;
};

export function isSemanticEnabled(storage: Pick<Storage, 'getItem'> | undefined = typeof localStorage === 'undefined' ? undefined : localStorage): boolean {
  try {
    return storage?.getItem(ENABLED_KEY) === '1';
  } catch {
    return false;
  }
}

export function setSemanticEnabled(enabled: boolean, storage: Pick<Storage, 'setItem' | 'removeItem'> | undefined = typeof localStorage === 'undefined' ? undefined : localStorage): void {
  try {
    if (!storage) return;
    if (enabled) storage.setItem(ENABLED_KEY, '1');
    else storage.removeItem(ENABLED_KEY);
  } catch {
    // Ignore storage quota or private-mode errors.
  }
}

/**
 * Skips notes in _Trash/ and those kept out of All Notes
 * (Songs, Lightr, Inspiration, House, Kanban boards, and Mind Map boards).
 */
export function isSemanticEligible(note: Note): boolean {
  if (note.partial) return false;
  if (note.path.startsWith('_Trash/') || note.folder === '_Trash' || note.folder.startsWith('_Trash/')) return false;
  const top = (note.folder || note.path.split('/').slice(0, -1).join('/')).split('/')[0];
  if (top) {
    const base = top.replace(/ \d+$/, '');
    if (EXCLUDED_TOP_FOLDERS.has(base)) return false;
  }
  if (note.kind && EXCLUDED_KINDS.has(note.kind)) return false;
  if (note.body.includes('<!-- dear-kanban') || note.body.includes('<!-- dear-mindmap')) return false;
  return extractSemanticText(note).length > 0;
}

/** Plain text representation of a note for local embedding (strips front matter and inline image data). */
export function extractSemanticText(note: Note): string {
  const { rest } = splitFrontMatter(note.body);
  const cleaned = rest
    .replace(/!\[([^\]]*)\]\(data:[^)]*\)/g, '$1')
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/`([^`\n]+)`/g, '$1')
    .replace(/[#>*_~|-]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  const combined = note.title && !cleaned.toLowerCase().startsWith(note.title.toLowerCase())
    ? `${note.title}. ${cleaned}`
    : cleaned || note.title;
  return combined.trim().slice(0, MAX_TEXT_CHARS);
}

/** Deterministic FNV-1a 32-bit hex hash for cache invalidation. */
export function contentHash(text: string): string {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return (hash >>> 0).toString(16).padStart(8, '0');
}

export function normalizeVector(vector: number[]): number[] {
  let norm = 0;
  for (let i = 0; i < vector.length; i++) norm += vector[i] * vector[i];
  if (norm <= 0) return vector.slice();
  const inv = 1 / Math.sqrt(norm);
  return vector.map(v => v * inv);
}

export function cosineSimilarity(a: readonly number[], b: readonly number[]): number {
  if (a.length === 0 || a.length !== b.length) return 0;
  let dot = 0;
  let na = 0;
  let nb = 0;
  for (let i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na <= 0 || nb <= 0) return 0;
  return dot / (Math.sqrt(na) * Math.sqrt(nb));
}

export function memorySemanticStorage(): SemanticStorage {
  let rows: SemanticEntry[] = [];
  return {
    async load() { return rows.map(r => ({ ...r, vector: r.vector.slice() })); },
    async save(entries) { rows = entries.map(r => ({ ...r, vector: r.vector.slice() })); },
    async clear() { rows = []; },
  };
}

const IDB_NAME = 'dear-semantic-index';
const IDB_STORE = 'vectors';

function openIDB(): Promise<IDBDatabase | undefined> {
  if (typeof indexedDB === 'undefined') return Promise.resolve(undefined);
  return new Promise(resolve => {
    try {
      const req = indexedDB.open(IDB_NAME, 1);
      req.onupgradeneeded = () => {
        if (!req.result.objectStoreNames.contains(IDB_STORE)) {
          req.result.createObjectStore(IDB_STORE, { keyPath: 'id' });
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => resolve(undefined);
    } catch {
      resolve(undefined);
    }
  });
}

export function indexedDBSemanticStorage(): SemanticStorage {
  return {
    async load() {
      const db = await openIDB();
      if (!db) return [];
      return new Promise(resolve => {
        try {
          const tx = db.transaction(IDB_STORE, 'readonly');
          const req = tx.objectStore(IDB_STORE).getAll();
          req.onsuccess = () => resolve(Array.isArray(req.result) ? (req.result as SemanticEntry[]) : []);
          req.onerror = () => resolve([]);
        } catch {
          resolve([]);
        }
      });
    },
    async save(entries) {
      const db = await openIDB();
      if (!db) return;
      return new Promise(resolve => {
        try {
          const tx = db.transaction(IDB_STORE, 'readwrite');
          const store = tx.objectStore(IDB_STORE);
          store.clear();
          for (const entry of entries) store.put(entry);
          tx.oncomplete = () => resolve();
          tx.onerror = () => resolve();
        } catch {
          resolve();
        }
      });
    },
    async clear() {
      const db = await openIDB();
      if (!db) return;
      return new Promise(resolve => {
        try {
          const tx = db.transaction(IDB_STORE, 'readwrite');
          tx.objectStore(IDB_STORE).clear();
          tx.oncomplete = () => resolve();
          tx.onerror = () => resolve();
        } catch {
          resolve();
        }
      });
    },
  };
}

export class SemanticIndex {
  private entries = new Map<string, SemanticEntry>();
  private loaded = false;
  private storage: SemanticStorage;

  constructor(storage: SemanticStorage = indexedDBSemanticStorage()) {
    this.storage = storage;
  }

  get size(): number {
    return this.entries.size;
  }

  getEntry(id: string): SemanticEntry | undefined {
    return this.entries.get(id);
  }

  async load(): Promise<void> {
    if (this.loaded) return;
    this.loaded = true;
    const rows = await this.storage.load();
    this.entries.clear();
    for (const row of rows) {
      if (row && typeof row.id === 'string' && typeof row.hash === 'string' && typeof row.model === 'string' && Array.isArray(row.vector)) {
        this.entries.set(row.id, row);
      }
    }
  }

  async clear(): Promise<void> {
    this.entries.clear();
    await this.storage.clear();
  }

  /** Reconciles the local index with the current note list: prunes ineligible/deleted notes and embeds changed ones. */
  async reconcile(
    notes: readonly Note[],
    embedder: Embedder,
    onProgress?: (done: number, total: number) => void,
  ): Promise<{ indexed: number; removed: number }> {
    await this.load();
    const eligible = notes.filter(isSemanticEligible);
    const keepIDs = new Set(eligible.map(n => n.id));
    let removed = 0;
    for (const id of [...this.entries.keys()]) {
      if (!keepIDs.has(id)) {
        this.entries.delete(id);
        removed++;
      }
    }

    const pending: Array<{ note: Note; text: string; hash: string }> = [];
    for (const note of eligible) {
      const text = extractSemanticText(note);
      const hash = contentHash(text);
      const existing = this.entries.get(note.id);
      if (!existing || existing.hash !== hash || existing.model !== embedder.modelId) {
        pending.push({ note, text, hash });
      }
    }

    let indexed = 0;
    for (let i = 0; i < pending.length; i++) {
      const item = pending[i];
      const raw = await embedder.embed(item.text);
      const vector = normalizeVector(raw);
      this.entries.set(item.note.id, {
        id: item.note.id,
        hash: item.hash,
        model: embedder.modelId,
        vector,
      });
      indexed++;
      onProgress?.(indexed, pending.length);
    }

    if (indexed > 0 || removed > 0) {
      await this.storage.save([...this.entries.values()]);
    }
    return { indexed, removed };
  }

  search(queryVector: readonly number[], notes: readonly Note[], threshold = SEARCH_THRESHOLD, limit = 50): SemanticMatch[] {
    const q = normalizeVector([...queryVector]);
    const matches: SemanticMatch[] = [];
    for (const note of notes) {
      if (!isSemanticEligible(note)) continue;
      const entry = this.entries.get(note.id);
      if (!entry) continue;
      const score = cosineSimilarity(q, entry.vector);
      if (score >= threshold) matches.push({ note, score });
    }
    matches.sort((a, b) => b.score - a.score);
    return matches.slice(0, limit);
  }

  relatedNotes(noteId: string, notes: readonly Note[], limit = 5, threshold = RELATED_THRESHOLD): SemanticMatch[] {
    const source = this.entries.get(noteId);
    if (!source) return [];
    const matches: SemanticMatch[] = [];
    for (const note of notes) {
      if (note.id === noteId || !isSemanticEligible(note)) continue;
      const entry = this.entries.get(note.id);
      if (!entry || entry.model !== source.model) continue;
      const score = cosineSimilarity(source.vector, entry.vector);
      if (score >= threshold) matches.push({ note, score });
    }
    matches.sort((a, b) => b.score - a.score);
    return matches.slice(0, limit);
  }

  duplicateHints(noteId: string, notes: readonly Note[], threshold = DUPLICATE_THRESHOLD): SemanticMatch[] {
    return this.relatedNotes(noteId, notes, 3, threshold);
  }
}

/** Lazy on-device embedder backed by @huggingface/transformers (downloaded only when enabled). */
export class TransformersEmbedder implements Embedder {
  readonly modelId = SEMANTIC_MODEL_ID;
  private extractorPromise: Promise<(text: string, opts: { pooling: 'mean'; normalize: boolean }) => Promise<{ data: Float32Array | number[] }>> | null = null;

  private async getExtractor() {
    if (!this.extractorPromise) {
      this.extractorPromise = (async () => {
        const { pipeline } = await import('@huggingface/transformers');
        const pipe = await pipeline('feature-extraction', this.modelId, { dtype: 'q8' });
        return pipe as unknown as (text: string, opts: { pooling: 'mean'; normalize: boolean }) => Promise<{ data: Float32Array | number[] }>;
      })();
    }
    return this.extractorPromise;
  }

  async embed(text: string): Promise<number[]> {
    const extractor = await this.getExtractor();
    const out = await extractor(text, { pooling: 'mean', normalize: true });
    return Array.from(out.data);
  }
}
