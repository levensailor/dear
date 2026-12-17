const namespace = '9b1c2d3e-4f50-4617-8899-aabbccddeeff';

export type KanbanCard = { id: string; title: string; text: string; order: number; rev: number };
export type KanbanLane = { id: string; name: string; order: number; rev: number; cards: KanbanCard[] };
export type KanbanTomb = { id: string; rev: number };
export type KanbanBoard = { lanes: KanbanLane[]; deleted: KanbanTomb[] };

export type ParsedBoard = { name: string; board: KanbanBoard };

function uuidBytes(id: string): Uint8Array {
  const hex = id.replace(/-/g, '');
  const bytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return bytes;
}

/** The same CloudKit note id on every client for one board name. */
export async function boardNoteID(name: string): Promise<string> {
  const key = `kanban\0${name.trim().toLowerCase()}`;
  const encoded = new TextEncoder().encode(key);
  const payload = new Uint8Array(16 + encoded.length);
  payload.set(uuidBytes(namespace));
  payload.set(encoded, 16);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', payload));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = [...digest.slice(0, 16)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}

export function freshBoard(laneID = ''): KanbanBoard {
  return { lanes: [{ id: laneID || crypto.randomUUID().toUpperCase(), name: 'To do', order: 0, rev: 1, cards: [] }], deleted: [] };
}

function clean(value: string): string {
  return value.replace(/-->/g, '').replace(/[\r\n]+/g, ' ').trim();
}

function card(value: unknown): KanbanCard | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as Partial<KanbanCard>;
  if (typeof row.id !== 'string' || !row.id) return;
  return {
    id: row.id,
    title: typeof row.title === 'string' && row.title.trim() ? clean(row.title) : 'task',
    text: typeof row.text === 'string' ? row.text.replace(/-->/g, '') : '',
    order: typeof row.order === 'number' && Number.isFinite(row.order) ? row.order : 0,
    rev: typeof row.rev === 'number' && Number.isFinite(row.rev) ? row.rev : 1,
  };
}

function lane(value: unknown): KanbanLane | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as Partial<KanbanLane>;
  if (typeof row.id !== 'string' || !row.id) return;
  const cards = Array.isArray(row.cards) ? row.cards.flatMap(item => { const next = card(item); return next ? [next] : []; }) : [];
  return {
    id: row.id,
    name: typeof row.name === 'string' && row.name.trim() ? clean(row.name) : 'Lane',
    order: typeof row.order === 'number' && Number.isFinite(row.order) ? row.order : 0,
    rev: typeof row.rev === 'number' && Number.isFinite(row.rev) ? row.rev : 1,
    cards,
  };
}

export function parseBoard(body: string): ParsedBoard | undefined {
  const start = body.indexOf('<!-- dear-kanban ');
  if (start < 0) return;
  const end = body.indexOf(' -->', start);
  if (end < 0) return;
  let raw: unknown;
  try { raw = JSON.parse(body.slice(start + '<!-- dear-kanban '.length, end)); }
  catch { return; }
  if (!raw || typeof raw !== 'object') return;
  const row = raw as { lanes?: unknown; deleted?: unknown };
  const lanes = Array.isArray(row.lanes) ? row.lanes.flatMap(item => { const next = lane(item); return next ? [next] : []; }) : [];
  if (!lanes.length) return;
  const deleted = Array.isArray(row.deleted) ? row.deleted.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const tomb = item as Partial<KanbanTomb>;
    if (typeof tomb.id !== 'string' || !tomb.id) return [];
    return [{ id: tomb.id, rev: typeof tomb.rev === 'number' && Number.isFinite(tomb.rev) ? tomb.rev : 1 }];
  }) : [];
  const heading = body.split(/\r?\n/).find(line => /^#\s+\S/.test(line))?.replace(/^#\s+/, '').trim() || 'Board';
  return { name: heading, board: { lanes, deleted } };
}

export function isBoard(body: string): boolean {
  return !!parseBoard(body);
}

function payload(board: KanbanBoard) {
  const lanes = [...board.lanes].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
  return {
    lanes: lanes.map(item => ({
      id: item.id,
      name: item.name,
      order: item.order,
      rev: item.rev,
      cards: [...item.cards].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id)).map(cardItem => ({
        id: cardItem.id, title: cardItem.title, text: cardItem.text, order: cardItem.order, rev: cardItem.rev,
      })),
    })),
    deleted: [...board.deleted].sort((a, b) => a.id.localeCompare(b.id)).slice(-400),
  };
}

function stable(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(stable);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.keys(value as Record<string, unknown>).sort().map(key => [key, stable((value as Record<string, unknown>)[key])]));
  }
  return value;
}

export function boardBody(name: string, board: KanbanBoard): string {
  const title = clean(name) || 'Board';
  return `# ${title}\n\n<!-- dear-kanban ${JSON.stringify(stable(payload(board)))} -->\n`;
}

type BoardNote = { folder: string; body: string; partial?: boolean; trashed?: boolean };
const boardNotes = new WeakMap<BoardNote, boolean>();

function isBoardNote(note: BoardNote): boolean {
  const cached = boardNotes.get(note);
  if (cached !== undefined) return cached;
  const board = !note.partial && isBoard(note.body);
  boardNotes.set(note, board);
  return board;
}

export function kanbanRoots(notes: readonly BoardNote[]): string[] {
  const found = new Set<string>();
  for (const note of notes) {
    if (note.trashed || !isBoardNote(note)) continue;
    const top = note.folder.split('/')[0];
    if (top) found.add(top);
  }
  return [...found].sort();
}

export function isKanbanFolder(folder: string | undefined, notes: readonly BoardNote[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return notes.some(note => (note.folder === top || note.folder.startsWith(`${top}/`)) && isBoardNote(note));
}

type Placed = KanbanCard & { lane: string };

function better(next: { id: string; rev: number; order: number }, current: { id: string; rev: number; order: number }): boolean {
  if (next.rev !== current.rev) return next.rev > current.rev;
  if (next.order !== current.order) return next.order > current.order;
  return next.id < current.id;
}

/** Union of two boards. The same card id stays one card. A tombstone hides it until a newer edit. */
export function mergeBoards(local: KanbanBoard, remote: KanbanBoard): KanbanBoard {
  const gone = new Map<string, number>();
  for (const item of [...local.deleted, ...remote.deleted]) gone.set(item.id, Math.max(gone.get(item.id) ?? 0, item.rev));
  const lanes = new Map<string, KanbanLane>();
  for (const laneItem of [...local.lanes, ...remote.lanes]) {
    if ((gone.get(laneItem.id) ?? 0) >= laneItem.rev) continue;
    const current = lanes.get(laneItem.id);
    if (!current || better(laneItem, current)) lanes.set(laneItem.id, { ...laneItem, cards: [] });
  }
  const cards = new Map<string, Placed>();
  for (const source of [local, remote]) {
    for (const laneItem of source.lanes) {
      for (const cardItem of laneItem.cards) {
        if ((gone.get(cardItem.id) ?? 0) >= cardItem.rev) continue;
        const placed = { ...cardItem, lane: laneItem.id };
        const current = cards.get(cardItem.id);
        if (!current || better(placed, current)) cards.set(cardItem.id, placed);
      }
    }
  }
  for (const cardItem of cards.values()) {
    const laneItem = lanes.get(cardItem.lane);
    if (!laneItem) continue;
    laneItem.cards.push({ id: cardItem.id, title: cardItem.title, text: cardItem.text, order: cardItem.order, rev: cardItem.rev });
  }
  const deleted = [...gone.entries()].map(([id, rev]) => ({ id, rev })).sort((a, b) => b.rev - a.rev).slice(0, 400);
  return { lanes: [...lanes.values()], deleted };
}

export function mergeBodies(local: string, remote: string): string | undefined {
  const left = parseBoard(local);
  const right = parseBoard(remote);
  if (!left || !right) return;
  return boardBody(left.name, mergeBoards(left.board, right.board));
}

function renumber(laneItem: KanbanLane): KanbanLane {
  return { ...laneItem, cards: laneItem.cards.map((item, order) => ({ ...item, order })) };
}

export function addCard(board: KanbanBoard, laneID: string, id = ''): KanbanBoard {
  return {
    ...board,
    lanes: board.lanes.map(laneItem => {
      if (laneItem.id !== laneID) return laneItem;
      const order = laneItem.cards.reduce((max, item) => Math.max(max, item.order), -1) + 1;
      const cardItem: KanbanCard = { id: id || crypto.randomUUID().toUpperCase(), title: 'task', text: '', order, rev: 1 };
      return { ...laneItem, cards: [...laneItem.cards, cardItem] };
    }),
  };
}

export function addLane(board: KanbanBoard, id = ''): KanbanBoard {
  const order = board.lanes.reduce((max, item) => Math.max(max, item.order), -1) + 1;
  return { ...board, lanes: [...board.lanes, { id: id || crypto.randomUUID().toUpperCase(), name: 'Lane', order, rev: 1, cards: [] }] };
}

export function renameLane(board: KanbanBoard, laneID: string, name: string): KanbanBoard {
  const next = clean(name);
  if (!next) return board;
  return { ...board, lanes: board.lanes.map(laneItem => laneItem.id === laneID && laneItem.name !== next ? { ...laneItem, name: next, rev: laneItem.rev + 1 } : laneItem) };
}

export function renameCard(board: KanbanBoard, cardID: string, title: string): KanbanBoard {
  const next = clean(title) || 'task';
  return {
    ...board,
    lanes: board.lanes.map(laneItem => ({
      ...laneItem,
      cards: laneItem.cards.map(item => item.id === cardID && item.title !== next ? { ...item, title: next, rev: item.rev + 1 } : item),
    })),
  };
}

export function setCardText(board: KanbanBoard, cardID: string, text: string): KanbanBoard {
  const next = text.replace(/-->/g, '');
  return {
    ...board,
    lanes: board.lanes.map(laneItem => ({
      ...laneItem,
      cards: laneItem.cards.map(item => item.id === cardID && item.text !== next ? { ...item, text: next, rev: item.rev + 1 } : item),
    })),
  };
}

function bury(board: KanbanBoard, id: string, rev: number): KanbanBoard {
  const deleted = board.deleted.filter(item => item.id !== id);
  deleted.push({ id, rev });
  return { ...board, deleted };
}

export function deleteCard(board: KanbanBoard, cardID: string): KanbanBoard {
  let rev = 1;
  const lanes = board.lanes.map(laneItem => ({
    ...laneItem,
    cards: laneItem.cards.filter(item => {
      if (item.id !== cardID) return true;
      rev = item.rev + 1;
      return false;
    }),
  }));
  return bury({ ...board, lanes }, cardID, rev);
}

export function deleteLane(board: KanbanBoard, laneID: string): KanbanBoard {
  const laneItem = board.lanes.find(item => item.id === laneID);
  if (!laneItem) return board;
  let next = bury(board, laneID, laneItem.rev + 1);
  for (const cardItem of laneItem.cards) next = bury(next, cardItem.id, cardItem.rev + 1);
  const lanes = next.lanes.filter(item => item.id !== laneID);
  return { ...next, lanes: lanes.length ? lanes : freshBoard().lanes };
}

export function moveCard(board: KanbanBoard, cardID: string, laneID: string, index: number): KanbanBoard {
  let moved: KanbanCard | undefined;
  const stripped = board.lanes.map(laneItem => ({
    ...laneItem,
    cards: laneItem.cards.filter(item => {
      if (item.id !== cardID) return true;
      moved = item;
      return false;
    }),
  }));
  if (!moved || !stripped.some(laneItem => laneItem.id === laneID)) return board;
  const cardItem = { ...moved, rev: moved.rev + 1 };
  const lanes = stripped.map(laneItem => {
    if (laneItem.id !== laneID) return renumber(laneItem);
    const cards = [...laneItem.cards];
    cards.splice(Math.max(0, Math.min(index, cards.length)), 0, cardItem);
    return renumber({ ...laneItem, cards });
  });
  const placed = lanes.every(laneItem => {
    const previous = board.lanes.find(item => item.id === laneItem.id);
    return !!previous && previous.cards.map(item => item.id).join('\0') === laneItem.cards.map(item => item.id).join('\0');
  });
  return placed ? board : { ...board, lanes };
}

/** `index` is the lane's place after it has been lifted out, which is what a column drop reports. */
export function moveLane(board: KanbanBoard, laneID: string, index: number): KanbanBoard {
  const lanes = [...board.lanes].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
  const from = lanes.findIndex(item => item.id === laneID);
  if (from < 0) return board;
  const [laneItem] = lanes.splice(from, 1);
  lanes.splice(Math.max(0, Math.min(index, lanes.length)), 0, laneItem);
  if (lanes.every((item, place) => item.id === [...board.lanes].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id))[place]?.id)) return board;
  return {
    ...board,
    lanes: lanes.map((item, order) => item.order === order ? item : { ...item, order, rev: item.rev + 1 }),
  };
}
