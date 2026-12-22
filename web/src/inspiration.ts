import { namedNoteID, primaryBoardID } from './kanban/model.ts';

const root = /^Inspiration(?: \d+)?$/;
const marker = '<!-- dear-inspiration ';

export type InspirationEntity = {
  id: string;
  kind: string;
  theta: number;
  phi: number;
  scale: number;
  title: string;
  body?: string;
  clipType?: string;
  blobId?: string;
  imageId?: string;
  color?: string;
};

export type InspirationViewState = { yaw: number; pitch: number };

export type InspirationBoard = {
  entities: InspirationEntity[];
  edges: { id: string; a: string; b: string }[];
  media: Record<string, string>;
  view?: InspirationViewState;
};

export function inspirationRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => root.test(folder)))].sort();
}

export function isInspirationFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && root.test(top);
}

type BoardNote = { id: string; folder: string; body: string; partial?: boolean; kind?: string };

/** The same CloudKit note id on every client for one Inspiration folder. */
export function inspirationNoteID(folder: string): Promise<string> {
  return namedNoteID('inspiration', folder.split('/')[0] ?? folder);
}

export function isBoardBody(body: string): boolean {
  return body.split('\n').some(line => line.startsWith(marker) && line.endsWith(' -->'));
}

/** Every live board note under the folder's top level. A note whose body has not loaded counts when iCloud marked it `inspiration`. */
export function inspirationBoards<T extends BoardNote>(notes: readonly T[], folder: string): T[] {
  const top = folder.split('/')[0];
  if (!top) return [];
  return notes.filter(note => !note.folder.startsWith('_Trash') && (note.folder === top || note.folder.startsWith(`${top}/`)) && (note.partial ? note.kind === 'inspiration' : isBoardBody(note.body)));
}

/** The board a folder shows: its stable id when present, else the lowest id, so the web, Mac, and iPhone agree. */
export function primaryInspirationNote<T extends BoardNote>(notes: readonly T[], folder: string, preferred?: string): T | undefined {
  const boards = inspirationBoards(notes, folder);
  const id = primaryBoardID(boards.map(note => note.id), preferred);
  return boards.find(note => note.id === id);
}

/** Bubbles, links, and photos of extra board notes join the primary board; the primary keeps its own copy of a shared id. */
export function mergeBoards(primary: InspirationBoard, extras: readonly InspirationBoard[]): InspirationBoard {
  const entities = [...primary.entities];
  const edges = [...primary.edges];
  const media = { ...primary.media };
  const seen = new Set(entities.map(item => item.id));
  const linked = new Set(edges.map(edge => edge.id));
  for (const extra of extras) {
    for (const item of extra.entities) {
      if (seen.has(item.id)) continue;
      seen.add(item.id);
      entities.push(item);
    }
    for (const edge of extra.edges) {
      if (linked.has(edge.id)) continue;
      linked.add(edge.id);
      edges.push(edge);
    }
    for (const [key, value] of Object.entries(extra.media)) if (!(key in media)) media[key] = value;
  }
  const used = new Set(entities.map(item => item.imageId).filter(Boolean));
  for (const key of Object.keys(media)) if (!used.has(key)) delete media[key];
  return { entities, edges, media, ...(primary.view ? { view: primary.view } : {}) };
}

export function emptyBoard(): InspirationBoard {
  return { entities: [], edges: [], media: {} };
}

export const BOARD_LIMIT = 900_000;

export function boardBody(board: InspirationBoard): string {
  return `# Inspiration\n\n${marker}${JSON.stringify({ version: 1, ...board })} -->\n`;
}

export function boardByteLength(board: InspirationBoard): number {
  return new TextEncoder().encode(boardBody(board)).length;
}

export function fitsBoardBudget(board: InspirationBoard, limit = BOARD_LIMIT): boolean {
  return boardByteLength(board) <= limit;
}

export function readBoard(body: string): InspirationBoard {
  const line = body.split('\n').find(item => item.startsWith(marker) && item.endsWith(' -->'));
  if (!line) return emptyBoard();
  try {
    const parsed = JSON.parse(line.slice(marker.length, -4)) as { version?: number; entities?: InspirationEntity[]; edges?: InspirationBoard['edges']; media?: Record<string, string>; view?: InspirationViewState };
    if (parsed.version !== undefined && parsed.version !== 1) return emptyBoard();
    const view = parsed.view && typeof parsed.view.yaw === 'number' && typeof parsed.view.pitch === 'number'
      ? { yaw: parsed.view.yaw, pitch: parsed.view.pitch }
      : undefined;
    return {
      entities: Array.isArray(parsed.entities) ? parsed.entities : [],
      edges: Array.isArray(parsed.edges) ? parsed.edges : [],
      media: parsed.media && typeof parsed.media === 'object' ? parsed.media : {},
      ...(view ? { view } : {}),
    };
  } catch {
    return emptyBoard();
  }
}
