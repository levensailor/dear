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
    if (parsed.version !== 1) return emptyBoard();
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
