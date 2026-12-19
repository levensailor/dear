import type { Note } from './library.ts';

/** Chord pills the iPhone stage view can place. Same set as the lyrics manager. */
export const tabNotes = [
  'A', 'A#', 'B', 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#',
  'Am', 'A#m', 'Bm', 'Cm', 'C#m', 'Dm', 'D#m', 'Em', 'Fm', 'F#m', 'Gm', 'G#m',
] as const;

export type TabNote = (typeof tabNotes)[number];

export type TabPlacement = { id: string; note: TabNote; x: number; y: number };

export type SongTabs = { version: 1; pages: { pageIndex: number; notes: TabPlacement[] }[] };

export type SongFields = {
  startsOn: string;
  hidden: boolean;
  sort: number;
  tabs: SongTabs;
};

export const emptyTabs = (): SongTabs => ({ version: 1, pages: [] });

/** Song names in the list: as large as the pill's height allows, shrunk until they fit its width. */
export const songTitleSize = { min: 9, max: 20 };

/** The font size at which text that is `natural` pixels wide at `max` fits in `available` pixels. */
export function fitFontSize(available: number, natural: number, min = songTitleSize.min, max = songTitleSize.max): number {
  if (!(available > 0) || !(natural > 0)) return max;
  return Math.min(max, Math.max(min, Math.floor((max * available / natural) * 10) / 10));
}

const songRoot = /^Songs(?: \d+)?$/;
const marker = /^<!-- dear-song (.*) -->$/;

export function songRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => songRoot.test(folder)))].sort();
}

export function isSongsFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && songRoot.test(top);
}

export function splitByPageMarkers(lyrics: string): string[] {
  const text = lyrics.replaceAll('\\n', '\n');
  if (!text) return [''];
  const pages: string[] = [];
  let current: string[] = [];
  for (const line of text.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (trimmed === '#####' || trimmed.startsWith('#####') || trimmed.endsWith('#####')) {
      if (current.length) {
        pages.push(current.join('\n'));
        current = [];
      }
      continue;
    }
    current.push(line);
  }
  if (current.length) pages.push(current.join('\n'));
  return pages.length ? pages : [text];
}

export function autoAddPageMarkers(lyrics: string, options: { maxLines?: number; maxCharacters?: number } = {}): string {
  const maxLines = options.maxLines ?? 28;
  const maxCharacters = options.maxCharacters ?? 850;
  const source = lyrics.replaceAll('\\n', '\n').split(/\r?\n/).filter(line => !isPageMarker(line));
  const pages: string[][] = [];
  let current: string[] = [];
  let characters = 0;
  for (const line of source) {
    const projectedLines = current.length + 1;
    const projectedCharacters = characters + line.length + (current.length ? 1 : 0);
    if (current.length && (projectedLines > maxLines || projectedCharacters > maxCharacters)) {
      pages.push(trimBlank(current));
      current = [];
      characters = 0;
    }
    current.push(line);
    characters += line.length + (current.length > 1 ? 1 : 0);
  }
  if (current.length) pages.push(trimBlank(current));
  return pages.filter(page => page.length).map(page => page.join('\n').trim()).join('\n#####\n');
}

export function renderInlineMarkers(text: string): string {
  return text.split(/\r?\n/).map(line => escapeHtml(line)
    .replace(/\*\*([^*]+)\*\*/g, '<mark class="pink">$1</mark>')
    .replace(/~~([^~]+)~~/g, '<mark class="green">$1</mark>')).join('\n');
}

export function songBody(title: string, lyrics: string, fields: SongFields): string {
  const name = title.replace(/[\r\n]+/g, ' ').trim() || 'Untitled song';
  const meta = JSON.stringify({
    v: 1,
    startsOn: fields.startsOn,
    hidden: fields.hidden,
    sort: fields.sort,
    tabs: fields.tabs,
  });
  const text = lyrics.replaceAll('\r\n', '\n');
  return `# ${name}\n\n<!-- dear-song ${meta} -->\n${text}`;
}

export function readSong(note: Pick<Note, 'title' | 'body'>): { title: string; lyrics: string; fields: SongFields } {
  const lines = note.body.replaceAll('\r\n', '\n').split('\n');
  let title = note.title === 'Untitled' ? '' : note.title;
  let meta: SongFields = { startsOn: '', hidden: false, sort: 0, tabs: emptyTabs() };
  const lyrics: string[] = [];
  let skippedTitle = false;
  for (const line of lines) {
    const marked = marker.exec(line.trim());
    if (marked) {
      meta = parseMeta(marked[1], meta);
      continue;
    }
    if (!skippedTitle && /^#{1,6}\s+/.test(line.trim())) {
      const heading = line.trim().replace(/^#{1,6}\s+/, '').trim();
      if (heading) title = heading;
      skippedTitle = true;
      continue;
    }
    lyrics.push(line);
  }
  while (lyrics[0] === '') lyrics.shift();
  return { title: title || 'Untitled song', lyrics: lyrics.join('\n'), fields: meta };
}

function parseMeta(raw: string, fallback: SongFields): SongFields {
  try {
    const value = JSON.parse(raw) as Partial<{ startsOn: string; hidden: boolean; sort: number; tabs: SongTabs }>;
    const tabs = value.tabs && value.tabs.version === 1 && Array.isArray(value.tabs.pages) ? sanitizeTabs(value.tabs) : emptyTabs();
    return {
      startsOn: typeof value.startsOn === 'string' ? value.startsOn : fallback.startsOn,
      hidden: value.hidden === true,
      sort: typeof value.sort === 'number' && Number.isFinite(value.sort) ? value.sort : fallback.sort,
      tabs,
    };
  } catch {
    return fallback;
  }
}

function sanitizeTabs(tabs: SongTabs): SongTabs {
  const allowed = new Set<string>(tabNotes);
  const pages = tabs.pages.flatMap(page => {
    if (!page || !Number.isInteger(page.pageIndex) || page.pageIndex < 0) return [];
    const notes = (page.notes ?? []).flatMap(note => {
      if (!note?.id || !allowed.has(note.note)) return [];
      if (typeof note.x !== 'number' || typeof note.y !== 'number') return [];
      return [{ id: note.id, note: note.note as TabNote, x: clamp01(note.x), y: clamp01(note.y) }];
    });
    return notes.length ? [{ pageIndex: page.pageIndex, notes }] : [];
  });
  return { version: 1, pages };
}

function clamp01(value: number): number {
  return Math.min(1, Math.max(0, value));
}

function isPageMarker(line: string): boolean {
  const trimmed = line.trim();
  return trimmed === '#####' || trimmed.startsWith('#####') || trimmed.endsWith('#####');
}

function trimBlank(lines: string[]): string[] {
  const next = [...lines];
  while (next.length && next.at(-1)?.trim() === '') next.pop();
  return next;
}

function escapeHtml(value: string): string {
  return value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&#039;');
}
