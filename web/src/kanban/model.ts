import { generateKeyBetween, generateNKeysBetween } from 'fractional-indexing';

/** v2 board note. Lanes live here; cards are KanbanCard records. Older clients only read `legacyMarker`. */
export const boardMarker = '<!-- dear-kanban2 ';
export const legacyMarker = '<!-- dear-kanban ';
const markerEnd = ' -->';
export const tombLimit = 400;
export const firstLaneName = 'To do';
export const newLaneName = 'Lane';
export const newCardTitle = 'task';
export const defaultBoardName = 'Board';
export const trashRetentionMs = 30 * 24 * 60 * 60 * 1000;
const boardNamespace = '9b1c2d3e-4f50-4617-8899-aabbccddeeff';

export type Lane = { id: string; name: string; rank: string; rev: number };
export type Tomb = { id: string; rev: number };
/** A card still embedded in a board note written by an older client, waiting to become a record. */
export type LegacyCard = { id: string; lane: string; title: string; text: string; rank: string; rev: number };
export type BoardDoc = { name: string; lanes: Lane[]; deleted: Tomb[]; cards: LegacyCard[]; version: 1 | 2 };

/** One KanbanCard record. `trashed` is 0 or the time it was removed; `modified` is the time of the last change. */
export type Card = { id: string; board: string; lane: string; rank: string; title: string; text: string; rev: number; trashed: number; modified: number };
export type CardField = 'placement' | 'title' | 'text' | 'trashed';
export const cardFields: readonly CardField[] = ['placement', 'title', 'text', 'trashed'];

export function clean(value: string): string {
  // eslint-disable-next-line no-control-regex
  return value.replace(/-->/g, '').replace(/[\u0000-\u001f\u007f]+/g, ' ').trim();
}

export function cleanText(value: string): string {
  return value.replace(/-->/g, '');
}

export function byRank(a: { rank: string; id: string }, b: { rank: string; id: string }): number {
  if (a.rank !== b.rank) return a.rank < b.rank ? -1 : 1;
  return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
}

const rankPattern = /^[A-Za-z][0-9A-Za-z]*$/;

/** True when `rank` is a key the fractional index accepts. */
export function validRank(rank: string): boolean {
  if (!rankPattern.test(rank)) return false;
  try { generateKeyBetween(rank, null); return true; } catch { return false; }
}

/** A rank strictly after `before` and before `after`. Ties and broken ranks fall back to a key after `before`. */
export function rankBetween(before: string | null, after: string | null): string {
  const low = before && validRank(before) ? before : null;
  const high = after && validRank(after) ? after : null;
  if (low && high && low >= high) return generateKeyBetween(low, null);
  return generateKeyBetween(low, high);
}

export function ranks(count: number): string[] {
  return generateNKeysBetween(null, null, count);
}

function uuidBytes(id: string): Uint8Array {
  const hex = id.replace(/-/g, '');
  const bytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return bytes;
}

/** The same CloudKit note id on every client for one board name. */
export async function boardNoteID(name: string): Promise<string> {
  return namedNoteID('kanban', name);
}

/** A version 5 UUID of `kind` and the folder name, matching `Kanban.noteID(kind:folder:)` on the Mac and iPhone. */
export async function namedNoteID(kind: string, name: string): Promise<string> {
  const key = `${kind}\0${name.trim().toLowerCase()}`;
  const encoded = new TextEncoder().encode(key);
  const payload = new Uint8Array(16 + encoded.length);
  payload.set(uuidBytes(boardNamespace));
  payload.set(encoded, 16);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', payload));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = [...digest.slice(0, 16)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}

export function newID(): string {
  return crypto.randomUUID().toUpperCase();
}

export function freshDoc(name: string, laneID = newID()): BoardDoc {
  return { name: clean(name) || defaultBoardName, lanes: [{ id: laneID, name: firstLaneName, rank: ranks(1)[0], rev: 1 }], deleted: [], cards: [], version: 2 };
}

type Row = Record<string, unknown>;
const text = (value: unknown, fallback = '') => typeof value === 'string' ? value : fallback;
const whole = (value: unknown, fallback: number) => typeof value === 'number' && Number.isFinite(value) ? Math.trunc(value) : fallback;
const rows = (value: unknown): Row[] => Array.isArray(value) ? value.filter((item): item is Row => !!item && typeof item === 'object') : [];

function readTombs(value: unknown): Tomb[] {
  return rows(value).flatMap(row => {
    const id = text(row.id);
    return id ? [{ id, rev: whole(row.rev, 1) }] : [];
  });
}

function heading(body: string): string {
  const line = body.split(/\r?\n/).find(item => /^#\s+\S/.test(item));
  return clean(line?.replace(/^#\s+/, '') ?? '') || defaultBoardName;
}

function marked(body: string, marker: string): Row | undefined {
  const start = body.indexOf(marker);
  if (start < 0) return;
  const end = body.indexOf(markerEnd, start + marker.length);
  if (end < 0) return;
  try {
    const raw: unknown = JSON.parse(body.slice(start + marker.length, end));
    return raw && typeof raw === 'object' && !Array.isArray(raw) ? raw as Row : undefined;
  } catch {
    return undefined;
  }
}

function readV2(raw: Row, name: string): BoardDoc {
  const lanes = rows(raw.lanes).flatMap(row => {
    const id = text(row.id);
    if (!id) return [];
    const rank = text(row.rank);
    return [{ id, name: clean(text(row.name)) || newLaneName, rank: validRank(rank) ? rank : '', rev: Math.max(1, whole(row.rev, 1)) }];
  });
  const cards = rows(raw.cards).flatMap(row => {
    const id = text(row.id);
    const lane = text(row.lane);
    if (!id || !lane) return [];
    const rank = text(row.rank);
    return [{ id, lane, title: clean(text(row.title)) || newCardTitle, text: cleanText(text(row.text)), rank: validRank(rank) ? rank : '', rev: Math.max(1, whole(row.rev, 1)) }];
  });
  return repairRanks({ name, lanes, deleted: readTombs(raw.deleted), cards, version: 2 });
}

/** A v1 note keeps `order` numbers. They become ranks in the same order on every client. */
function readV1(raw: Row, name: string): BoardDoc | undefined {
  type Old = { id: string; order: number };
  const sorted = <T extends Old>(items: T[]) => [...items].sort((a, b) => a.order - b.order || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  const lanes = sorted(rows(raw.lanes).flatMap(row => {
    const id = text(row.id);
    return id ? [{ id, name: clean(text(row.name)) || newLaneName, order: whole(row.order, 0), rev: Math.max(1, whole(row.rev, 1)), cards: rows(row.cards) }] : [];
  }));
  if (!lanes.length) return;
  const laneRanks = ranks(lanes.length);
  const cards: LegacyCard[] = [];
  for (const lane of lanes) {
    const laneCards = sorted(lane.cards.flatMap(row => {
      const id = text(row.id);
      return id ? [{ id, title: clean(text(row.title)) || newCardTitle, text: cleanText(text(row.text)), order: whole(row.order, 0), rev: Math.max(1, whole(row.rev, 1)) }] : [];
    }));
    const cardRanks = ranks(laneCards.length);
    laneCards.forEach((card, index) => cards.push({ id: card.id, lane: lane.id, title: card.title, text: card.text, rank: cardRanks[index], rev: card.rev }));
  }
  return {
    name,
    lanes: lanes.map((lane, index) => ({ id: lane.id, name: lane.name, rank: laneRanks[index], rev: lane.rev })),
    deleted: readTombs(raw.deleted),
    cards,
    version: 1,
  };
}

/** Gives any lane or card without a usable rank a rank after the ranked ones, in id order. */
function repairRanks(doc: BoardDoc): BoardDoc {
  const fix = <T extends { id: string; rank: string }>(items: T[], group: (item: T) => string): T[] => {
    if (items.every(item => item.rank)) return items;
    const last = new Map<string, string>();
    for (const item of [...items].filter(entry => entry.rank).sort(byRank)) last.set(group(item), item.rank);
    return [...items].sort((a, b) => (a.rank ? 0 : 1) - (b.rank ? 0 : 1) || (a.id < b.id ? -1 : 1)).map(item => {
      if (item.rank) return item;
      const rank = rankBetween(last.get(group(item)) ?? null, null);
      last.set(group(item), rank);
      return { ...item, rank };
    });
  };
  return { ...doc, lanes: fix(doc.lanes, () => ''), cards: fix(doc.cards, card => card.lane) };
}

export function parseBoard(body: string): BoardDoc | undefined {
  const name = heading(body);
  const v2 = marked(body, boardMarker);
  if (v2) return readV2(v2, name);
  const v1 = marked(body, legacyMarker);
  return v1 ? readV1(v1, name) : undefined;
}

/** A board note is a board, not a note, so All Notes leaves it out, including before its body loads. */
export function isBoardListing(note: { body: string; partial?: boolean; kind?: string }): boolean {
  return note.kind === 'kanban' || note.body.includes('<!-- dear-kanban');
}

export function isBoard(body: string): boolean {
  return body.includes('<!-- dear-kanban') && !!parseBoard(body);
}

type FolderNote = { folder: string; body: string; path?: string; partial?: boolean };
const trashFolder = '_Trash';

/** A note in the Trash is never a board, so a trashed board note does not make `_Trash` look like a board folder. */
function inTrash(note: FolderNote): boolean {
  return note.folder === trashFolder || note.folder.startsWith(`${trashFolder}/`) || !!note.path?.startsWith(`${trashFolder}/`);
}
const boardNotes = new WeakMap<FolderNote, boolean>();

/** Whether a note is a board. Remembered per note object, so the sidebar does not parse every body on each render. */
function isBoardNote(note: FolderNote): boolean {
  const cached = boardNotes.get(note);
  if (cached !== undefined) return cached;
  const board = !note.partial && isBoard(note.body);
  boardNotes.set(note, board);
  return board;
}

export function kanbanRoots(notes: readonly FolderNote[]): string[] {
  const found = new Set<string>();
  for (const note of notes) {
    if (inTrash(note) || !isBoardNote(note)) continue;
    const top = note.folder.split('/')[0];
    if (top) found.add(top);
  }
  return [...found].sort();
}

export function isKanbanFolder(folder: string | undefined, notes: readonly FolderNote[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  if (top === trashFolder) return false;
  return notes.some(note => !inTrash(note) && (note.folder === top || note.folder.startsWith(`${top}/`)) && isBoardNote(note));
}

/**
 * The board note a folder shows: the primary one when a folder holds more than one. A note whose body has not
 * loaded counts when iCloud marked it `kanban`, so the choice does not change as bodies arrive.
 */
export function boardNoteIn<T extends FolderNote & { id: string; kind?: string }>(notes: readonly T[], folder: string, preferred?: string): T | undefined {
  const top = folder.split('/')[0];
  if (!top) return;
  const boards = notes.filter(note => !inTrash(note) && (note.folder === top || note.folder.startsWith(`${top}/`)) && (isBoardNote(note) || (!!note.partial && note.kind === 'kanban')));
  const id = primaryBoardID(boards.map(note => note.id), preferred);
  return boards.find(note => note.id === id);
}

/** JSON.stringify's string escaping, written out so the Mac and iPhone can produce the same bytes. */
export function jsonString(value: string): string {
  return JSON.stringify(value);
}

function json(value: unknown): string {
  if (typeof value === 'string') return jsonString(value);
  if (typeof value === 'number') return String(value);
  if (Array.isArray(value)) return `[${value.map(json).join(',')}]`;
  const row = value as Row;
  return `{${Object.keys(row).sort().map(key => `${jsonString(key)}:${json(row[key])}`).join(',')}}`;
}

function keptTombs(tombs: Tomb[]): Tomb[] {
  const best = new Map<string, number>();
  for (const tomb of tombs) best.set(tomb.id, Math.max(best.get(tomb.id) ?? 0, tomb.rev));
  return [...best.entries()]
    .map(([id, rev]) => ({ id, rev }))
    .sort((a, b) => b.rev - a.rev || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))
    .slice(0, tombLimit)
    .sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

/** The one canonical text for a board. Keys are sorted, so equal boards are equal strings on every client. */
export function boardBody(doc: BoardDoc): string {
  const payload: Row = {
    deleted: keptTombs(doc.deleted).map(tomb => ({ id: tomb.id, rev: tomb.rev })),
    lanes: [...doc.lanes].sort(byRank).map(lane => ({ id: lane.id, name: clean(lane.name) || newLaneName, rank: lane.rank, rev: lane.rev })),
    v: 2,
  };
  if (doc.cards.length) {
    payload.cards = [...doc.cards].sort((a, b) => (a.lane < b.lane ? -1 : a.lane > b.lane ? 1 : byRank(a, b)))
      .map(card => ({ id: card.id, lane: card.lane, rank: card.rank, rev: card.rev, text: cleanText(card.text), title: clean(card.title) || newCardTitle }));
  }
  return `# ${clean(doc.name) || defaultBoardName}\n\n${boardMarker}${json(payload)}${markerEnd}\n`;
}

function compare(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

function betterLane(next: Lane, current: Lane): boolean {
  if (next.rev !== current.rev) return next.rev > current.rev;
  return (compare(next.rank, current.rank) || compare(next.name, current.name) || compare(next.id, current.id)) < 0;
}

function betterLegacy(next: LegacyCard, current: LegacyCard): boolean {
  if (next.rev !== current.rev) return next.rev > current.rev;
  return (compare(next.lane, current.lane) || compare(next.rank, current.rank) || compare(next.title, current.title) || compare(next.text, current.text)) < 0;
}

/** Union of two boards. A higher revision wins; a tombstone hides a lane or card until a newer edit. */
export function mergeDocs(local: BoardDoc, remote: BoardDoc): BoardDoc {
  const deleted = keptTombs([...local.deleted, ...remote.deleted]);
  const gone = new Map(deleted.map(tomb => [tomb.id, tomb.rev]));
  const lanes = new Map<string, Lane>();
  for (const lane of [...local.lanes, ...remote.lanes]) {
    if ((gone.get(lane.id) ?? 0) >= lane.rev) continue;
    const current = lanes.get(lane.id);
    if (!current || betterLane(lane, current)) lanes.set(lane.id, lane);
  }
  const cards = new Map<string, LegacyCard>();
  for (const card of [...local.cards, ...remote.cards]) {
    if ((gone.get(card.id) ?? 0) >= card.rev) continue;
    const current = cards.get(card.id);
    if (!current || betterLegacy(card, current)) cards.set(card.id, card);
  }
  return { name: local.name, lanes: [...lanes.values()].sort(byRank), deleted, cards: [...cards.values()], version: 2 };
}

/** The merged text of two board notes, or undefined when either one is not a board. */
export function mergeBodies(local: string, remote: string): string | undefined {
  const left = parseBoard(local);
  const right = parseBoard(remote);
  if (!left || !right) return;
  return boardBody(mergeDocs(left, right));
}

export function sortedLanes(doc: BoardDoc): Lane[] {
  return [...doc.lanes].sort(byRank);
}

export function addLane(doc: BoardDoc, id = newID()): BoardDoc {
  const last = sortedLanes(doc).at(-1)?.rank ?? null;
  return { ...doc, lanes: [...doc.lanes, { id, name: newLaneName, rank: rankBetween(last, null), rev: 1 }] };
}

export function renameLane(doc: BoardDoc, laneID: string, name: string): BoardDoc {
  const next = clean(name);
  if (!next) return doc;
  let changed = false;
  const lanes = doc.lanes.map(lane => {
    if (lane.id !== laneID || lane.name === next) return lane;
    changed = true;
    return { ...lane, name: next, rev: lane.rev + 1 };
  });
  return changed ? { ...doc, lanes } : doc;
}

/** `index` is the lane's place among the other lanes. Only the moved lane changes. */
export function moveLane(doc: BoardDoc, laneID: string, index: number): BoardDoc {
  const ordered = sortedLanes(doc);
  const from = ordered.findIndex(lane => lane.id === laneID);
  if (from < 0) return doc;
  const others = ordered.filter(lane => lane.id !== laneID);
  const at = Math.max(0, Math.min(index, others.length));
  if (at === from) return doc;
  const rank = rankBetween(others[at - 1]?.rank ?? null, others[at]?.rank ?? null);
  return { ...doc, lanes: doc.lanes.map(lane => lane.id === laneID ? { ...lane, rank, rev: lane.rev + 1 } : lane) };
}

export function bury(doc: BoardDoc, id: string, rev: number): BoardDoc {
  return { ...doc, deleted: [...doc.deleted.filter(tomb => tomb.id !== id), { id, rev }] };
}

/** Removes a lane. A board keeps at least one lane, so removing the last one starts a fresh one. */
export function deleteLane(doc: BoardDoc, laneID: string, freshID = newID()): BoardDoc {
  const lane = doc.lanes.find(item => item.id === laneID);
  if (!lane) return doc;
  const next = bury(doc, laneID, lane.rev + 1);
  const lanes = next.lanes.filter(item => item.id !== laneID);
  return { ...next, lanes: lanes.length ? lanes : [{ id: freshID, name: firstLaneName, rank: ranks(1)[0], rev: 1 }] };
}

/** Live cards of one board, by lane id. A card whose lane is gone shows in the first lane. */
export function placeCards(doc: BoardDoc, cards: Iterable<Card>): Map<string, Card[]> {
  const lanes = sortedLanes(doc);
  const placed = new Map<string, Card[]>(lanes.map(lane => [lane.id, []]));
  const first = lanes[0]?.id;
  for (const card of cards) {
    if (card.trashed) continue;
    const target = placed.get(card.lane) ?? (first ? placed.get(first) : undefined);
    target?.push(card);
  }
  for (const list of placed.values()) list.sort(byRank);
  return placed;
}

export function newCard(board: string, lane: string, after: string | null, now: number, id = newID()): Card {
  return { id, board, lane, rank: rankBetween(after, null), title: newCardTitle, text: '', rev: 1, trashed: 0, modified: now };
}

/** At most this many cards come from one selection. */
export const selectionLimit = 50;

/** One card title per selected line, without list, task, quote, or heading marks. Blank lines and rules are skipped. */
export function selectionTitles(selection: string): string[] {
  const titles: string[] = [];
  for (const raw of selection.split(/\r?\n/)) {
    const trimmed = raw.trim();
    if (/^([-*_])(?:\s*\1){2,}$/.test(trimmed)) continue;
    const line = trimmed
      .replace(/^(?:>\s*)+/, '')
      .replace(/^(?:[-*+]|\d{1,9}[.)])\s+/, '')
      .replace(/^\[[ xX]\]\s+/, '')
      .replace(/^#{1,6}\s+/, '');
    const title = clean(line);
    if (title) titles.push(title);
    if (titles.length === selectionLimit) break;
  }
  return titles;
}

/** Card text that links back to the note a selection came from. */
export function sourceLink(noteTitle: string): string {
  const name = clean(noteTitle).replace(/[[\]|]/g, '').trim() || 'Untitled';
  return `From [[${name}]]`;
}

/** Cards for each title at the end of a lane, in order, each linking to the source note. */
export function selectionCards(board: string, lane: string, after: string | null, titles: readonly string[], text: string, now: number): Card[] {
  const cards: Card[] = [];
  let previous = after;
  for (const title of titles) {
    const card = { ...newCard(board, lane, previous, now), title: clean(title) || newCardTitle, text: cleanText(text) };
    cards.push(card);
    previous = card.rank;
  }
  return cards;
}

/**
 * The card after a move, or undefined when it would not change. `index` is its place among the other live cards
 * in the target lane. Only the moved card changes, so a move is one record write.
 */
export function moveCard(doc: BoardDoc, cards: Iterable<Card>, cardID: string, laneID: string, index: number, now: number): Card | undefined {
  const all = [...cards];
  const card = all.find(item => item.id === cardID);
  if (!card || !doc.lanes.some(lane => lane.id === laneID)) return;
  const placed = placeCards(doc, all);
  const currentLane = [...placed.entries()].find(([, list]) => list.some(item => item.id === cardID))?.[0];
  const target = (placed.get(laneID) ?? []).filter(item => item.id !== cardID);
  const at = Math.max(0, Math.min(index, target.length));
  if (currentLane === laneID) {
    const from = (placed.get(laneID) ?? []).findIndex(item => item.id === cardID);
    if (from === at && card.lane === laneID) return;
  }
  const rank = rankBetween(target[at - 1]?.rank ?? null, target[at]?.rank ?? null);
  return { ...card, lane: laneID, rank, rev: card.rev + 1, modified: now };
}

export function editCard(card: Card, change: { title?: string; text?: string }, now: number): Card | undefined {
  const title = change.title === undefined ? card.title : (clean(change.title) || newCardTitle);
  const body = change.text === undefined ? card.text : cleanText(change.text);
  if (title === card.title && body === card.text) return;
  return { ...card, title, text: body, rev: card.rev + 1, modified: now };
}

export function trashCard(card: Card, now: number): Card {
  return { ...card, trashed: now, rev: card.rev + 1, modified: now };
}

export function restoreCard(card: Card, now: number): Card {
  return { ...card, trashed: 0, rev: card.rev + 1, modified: now };
}

/** The fields that differ between two versions of a card. */
export function changedFields(before: Card | undefined, after: Card): CardField[] {
  if (!before) return [...cardFields];
  const fields: CardField[] = [];
  if (before.board !== after.board || before.lane !== after.lane || before.rank !== after.rank) fields.push('placement');
  if (before.title !== after.title) fields.push('title');
  if (before.text !== after.text) fields.push('text');
  if (before.trashed !== after.trashed) fields.push('trashed');
  return fields;
}

/**
 * The server copy with this device's unsent fields laid on top. A field this device did not change takes the
 * server value, so a move here and a rename elsewhere both survive.
 */
export function mergeCard(server: Card, local: Card | undefined, dirty: ReadonlySet<CardField>): Card {
  if (!local || !dirty.size) return server;
  const next = { ...server, rev: Math.max(server.rev, local.rev), modified: Math.max(server.modified, local.modified) };
  if (dirty.has('placement')) { next.board = local.board; next.lane = local.lane; next.rank = local.rank; }
  if (dirty.has('title')) next.title = local.title;
  if (dirty.has('text')) next.text = local.text;
  if (dirty.has('trashed')) next.trashed = local.trashed;
  return next;
}

export type LegacyImport = { cards: Card[]; doc: BoardDoc };

/**
 * Turns cards embedded by an older client into card records, and returns the board note without them.
 * A record with a higher revision is kept. A tombstone removes a card whose revision it covers.
 * Running it again on the result changes nothing.
 */
export function importLegacy(doc: BoardDoc, board: string, known: ReadonlyMap<string, Card>, now: number): LegacyImport | undefined {
  const tombs = new Map(doc.deleted.map(tomb => [tomb.id, tomb.rev]));
  const upserts = new Map<string, Card>();
  for (const legacy of doc.cards) {
    const existing = known.get(legacy.id);
    if (!existing) {
      upserts.set(legacy.id, { id: legacy.id, board, lane: legacy.lane, rank: legacy.rank, title: legacy.title, text: legacy.text, rev: legacy.rev, trashed: 0, modified: now });
    } else if (existing.rev < legacy.rev) {
      upserts.set(legacy.id, { ...existing, board, lane: legacy.lane, rank: legacy.rank, title: legacy.title, text: legacy.text, rev: legacy.rev, trashed: 0, modified: now });
    } else if (!validRank(existing.rank)) {
      upserts.set(legacy.id, { ...existing, board, rank: existing.lane === legacy.lane ? legacy.rank : rankBetween(legacy.rank, null), modified: now });
    }
  }
  for (const card of known.values()) {
    if (card.board !== board || card.trashed || upserts.has(card.id)) continue;
    const rev = tombs.get(card.id);
    if (rev !== undefined && rev >= card.rev) upserts.set(card.id, { ...card, trashed: now, rev, modified: now });
  }
  if (!upserts.size && doc.version === 2 && !doc.cards.length) return;
  return { cards: [...upserts.values()], doc: { ...doc, cards: [], version: 2 } };
}

/** A card record without a usable rank, from an older client. A tombstone removes it; otherwise it goes last in its lane. */
export function settleUnranked(doc: BoardDoc, card: Card, cards: Iterable<Card>, now: number): Card | undefined {
  if (validRank(card.rank)) return;
  const tomb = doc.deleted.find(item => item.id === card.id);
  if (tomb && tomb.rev >= card.rev && !card.trashed) return { ...card, trashed: now, rev: tomb.rev, modified: now };
  const lane = doc.lanes.some(item => item.id === card.lane) ? card.lane : sortedLanes(doc)[0]?.id ?? card.lane;
  const last = [...cards].filter(item => item.lane === lane && item.id !== card.id && validRank(item.rank)).sort(byRank).at(-1)?.rank ?? null;
  return { ...card, lane, rank: rankBetween(last, null), modified: now };
}

/**
 * The board a folder shows when it holds more than one board note: the one with the folder's board id, otherwise the
 * lowest id. Every client picks the same note, so a card never belongs to a board another client is not showing.
 */
export function primaryBoardID(ids: readonly string[], preferred?: string): string | undefined {
  const upper = ids.map(id => id.toUpperCase());
  const wanted = preferred?.toUpperCase();
  if (wanted && upper.includes(wanted)) return ids[upper.indexOf(wanted)];
  return [...ids].sort((a, b) => compare(a.toUpperCase(), b.toUpperCase()))[0];
}

/**
 * Moves the cards of an extra board note in the same folder onto the primary board. A card keeps its lane when the
 * merged board has it and otherwise goes to the first lane; it lands after the primary board's cards in that lane.
 */
export function rehomeCards(merged: BoardDoc, primary: string, moving: readonly Card[], staying: readonly Card[], now: number): Card[] {
  const lanes = sortedLanes(merged);
  const first = lanes[0]?.id;
  const last = new Map<string, string>();
  for (const card of [...staying].filter(item => validRank(item.rank)).sort(byRank)) last.set(card.lane, card.rank);
  return [...moving].sort(byRank).map(card => {
    const lane = lanes.some(item => item.id === card.lane) ? card.lane : first ?? card.lane;
    const rank = rankBetween(last.get(lane) ?? null, null);
    last.set(lane, rank);
    return { ...card, board: primary, lane, rank, rev: card.rev + 1, modified: now };
  });
}

/** Trashed cards past the retention window, ready to delete for good. */
export function expiredCards(cards: Iterable<Card>, now: number): Card[] {
  return [...cards].filter(card => card.trashed > 0 && now - card.trashed > trashRetentionMs);
}
