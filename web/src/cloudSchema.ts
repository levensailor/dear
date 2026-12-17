// Fields and records from CLOUDKIT.md. The markdown body stays the document.
// Record names that would collide with an existing record use a distinct name.

import type { Appearance } from './appearance.ts';
import { billHistoryText, enteredBill, noteFromFields, parseBillHistory, repoFromNote, type Note } from './library.ts';
import { boardBody, mergeBoards, parseBoard, type KanbanBoard } from './kanban.ts';

export const notesZone = 'Notes';
export const noteRecordTypes = ['Note', 'Attachment', 'ExternalLink', 'KanbanCard', 'Statement'];
export const appearanceFieldsID = 'Dear-Appearance-fields-v1';
export const billFieldsID = 'Dear-Bill-Bridge-fields-v1';

const roots: [RegExp, string][] = [
  [/^Skills(?: \d+)?$/, 'skill'],
  [/^GitHub(?: \d+)?$/, 'repo'],
  [/^GitLab(?: \d+)?$/, 'repo'],
  [/^Dev(?: \d+)?$/, 'dev'],
  [/^Accounts(?: \d+)?$/, 'account'],
  [/^Bookmarks(?: \d+)?$/, 'bookmark'],
  [/^House(?: \d+)?$/, 'house'],
  [/^Crutch(?: \d+)?$/, 'lyrics'],
];

export type CloudValue = { value: string | number | string[] | { recordName: string; zoneID?: { zoneName: string }; action?: string }; type?: string };

export function noteKind(path: string, body: string): string {
  if (body.includes('<!-- dear-kanban ')) return 'kanban';
  if (body.includes('<!-- dear-repo')) return 'repo';
  const top = path.split('/').slice(0, -1).join('/').split('/')[0];
  return roots.find(([pattern]) => pattern.test(top))?.[1] ?? 'note';
}

export function linkRecordName(noteId: string): string {
  return `link-${noteId.toUpperCase()}`;
}

function reference(recordName: string, zone = notesZone): CloudValue {
  return { value: { recordName, zoneID: { zoneName: zone }, action: 'NONE' }, type: 'REFERENCE' };
}

/** Copies the list fields onto a note save. Body, path, modified, and pinned stay as they are. */
export function noteSaveFields(note: Note, body = note.body): Record<string, CloudValue> {
  const drafted = noteFromFields(note.id, note.path, body, note.modified, note.pinned);
  const kind = noteKind(note.path, body);
  const repo = kind === 'repo' ? repoFromNote(drafted.title, body) : undefined;
  const fields: Record<string, CloudValue> = {
    path: { value: note.path },
    body: { value: body },
    modified: { value: note.modified },
    pinned: { value: note.pinned ? 1 : 0 },
    title: { value: drafted.title },
    folder: { value: drafted.folder },
    kind: { value: kind },
    tags: { value: drafted.tags, type: 'STRING_LIST' },
    trashed: { value: note.path.startsWith('_Trash/') ? 1 : 0 },
    snippet: { value: excerpt(body) },
  };
  if (repo?.fullName.includes('/')) {
    fields.repoHost = { value: repo.host ?? 'github' };
    fields.repoFullName = { value: repo.fullName };
  }
  return fields;
}

function excerpt(body: string): string {
  const text = body.replace(/^---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)/, '').replace(/```[\s\S]*?(?:```|$)|`[^`\n]*`/g, ' ');
  const line = text.split(/\r?\n/).map(item => item.trim()).filter(item => item && !item.startsWith('#') && !item.startsWith('<!--') && !item.startsWith('```')).slice(0, 3).join(' ');
  return line.slice(0, 140);
}

type FieldBag = Record<string, { value?: unknown } | undefined>;

/** A shell uses the stored title, folder, and tags. A body still supplies the document. */
export function listedNote(note: Note, fields: FieldBag | undefined): Note {
  if (!fields) return note;
  const title = typeof fields.title?.value === 'string' && fields.title.value ? fields.title.value : note.title;
  const folder = typeof fields.folder?.value === 'string' ? fields.folder.value : note.folder;
  const tags = Array.isArray(fields.tags?.value) ? fields.tags.value.filter((tag): tag is string => typeof tag === 'string') : note.tags;
  const kind = typeof fields.kind?.value === 'string' ? fields.kind.value : note.kind;
  const repoHost = typeof fields.repoHost?.value === 'string' ? fields.repoHost.value : note.repoHost;
  const repoFullName = typeof fields.repoFullName?.value === 'string' ? fields.repoFullName.value : note.repoFullName;
  const snippet = typeof fields.snippet?.value === 'string' ? fields.snippet.value : note.snippet;
  return { ...note, title: note.body && !note.partial ? note.title : title, folder: note.body && !note.partial ? note.folder : folder, tags: note.body && !note.partial ? note.tags : tags, ...(kind ? { kind } : {}), ...(repoHost ? { repoHost } : {}), ...(repoFullName ? { repoFullName } : {}), ...(snippet ? { snippet } : {}) };
}

export type CloudLink = { noteId: string; host: string; fullName: string; hidden: boolean; kind: string; externalID: string };

export function linkFields(link: CloudLink): Record<string, CloudValue> {
  return {
    note: reference(link.noteId),
    kind: { value: link.kind },
    externalID: { value: link.externalID },
    fullName: { value: link.fullName },
    host: { value: link.host },
    hidden: { value: link.hidden ? 1 : 0 },
    target: { value: '' },
  };
}

export function linkFromFields(recordName: string, fields: FieldBag | undefined): CloudLink | undefined {
  const fullName = typeof fields?.fullName?.value === 'string' ? fields.fullName.value : '';
  if (!fullName.includes('/')) return;
  const note = fields?.note?.value;
  const noteId = note && typeof note === 'object' && 'recordName' in note ? String((note as { recordName?: string }).recordName ?? '') : recordName.replace(/^link-/, '');
  return {
    noteId: noteId.toUpperCase(),
    host: typeof fields?.host?.value === 'string' ? fields.host.value : 'github',
    fullName,
    hidden: fields?.hidden?.value === 1 || fields?.hidden?.value === '1',
    kind: typeof fields?.kind?.value === 'string' ? fields.kind.value : 'repo',
    externalID: typeof fields?.externalID?.value === 'string' ? fields.externalID.value : '',
  };
}

export type CloudCard = { id: string; boardId: string; lane: string; title: string; text: string; order: number; rev: number };

export function cardsFromBoard(boardId: string, board: KanbanBoard): CloudCard[] {
  return board.lanes.flatMap(lane => lane.cards.map(card => ({
    id: card.id, boardId, lane: lane.id, title: card.title, text: card.text, order: card.order, rev: card.rev,
  })));
}

export function cardFields(card: CloudCard): Record<string, CloudValue> {
  return {
    board: reference(card.boardId),
    lane: { value: card.lane },
    title: { value: card.title },
    text: { value: card.text },
    order: { value: card.order, type: 'DOUBLE' },
    rev: { value: card.rev, type: 'INT64' },
  };
}

function fieldNumber(value: unknown, fallback: number): number {
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  if (typeof value === 'string' && value.trim() && Number.isFinite(Number(value))) return Number(value);
  return fallback;
}

/**
 * The board note is what the Mac and iPhone write. Card records are the same cards.
 * One id stays one card: a higher revision wins, a tie keeps the higher order, and a tombstone stays deleted.
 * Lane names stay on the note. A card whose lane is not on the note is left out.
 */
export function mergeCloudCards(body: string, cards: readonly CloudCard[]): string {
  const parsed = parseBoard(body);
  if (!parsed || !cards.length) return body;
  const lanes = new Map(parsed.board.lanes.map(lane => [lane.id, [] as KanbanBoard['lanes'][number]['cards']]));
  for (const card of cards) {
    const lane = lanes.get(card.lane);
    if (!lane) continue;
    lane.push({
      id: card.id,
      title: card.title.trim() ? card.title : 'task',
      text: card.text,
      order: card.order,
      rev: card.rev,
    });
  }
  const remote: KanbanBoard = {
    lanes: parsed.board.lanes.map(lane => ({ ...lane, cards: lanes.get(lane.id) ?? [] })),
    deleted: parsed.board.deleted,
  };
  const next = boardBody(parsed.name, mergeBoards(parsed.board, remote));
  return next === body ? body : next;
}

export type CloudStatement = { id: string; accountId: string; period: string; amount: number; source: 'gmail' | 'entered' };

export function statementsFromBody(accountId: string, body: string): CloudStatement[] {
  return parseBillHistory(billHistoryText(body)).map(point => ({
    id: `${accountId}:${point.period}`,
    accountId,
    period: point.period,
    amount: Number(point.amount),
    source: 'gmail' as const,
  }));
}

export function statementFields(row: CloudStatement): Record<string, CloudValue> {
  return {
    account: reference(row.accountId),
    period: { value: row.period },
    amount: { value: row.amount, type: 'DOUBLE' },
    source: { value: row.source },
  };
}

/** Adds a Gmail month that the note does not already have. The typed bill is left as it is. */
export function applyStatements(body: string, rows: readonly CloudStatement[]): string {
  const typed = enteredBill(body);
  const known = new Set(parseBillHistory(billHistoryText(body)).map(point => point.period));
  const added = rows.filter(row => row.source === 'gmail' && !known.has(row.period) && row.amount >= 0);
  if (!added.length) return body;
  const history = [...parseBillHistory(billHistoryText(body)), ...added.map(row => ({ period: row.period, amount: row.amount.toFixed(2) }))];
  const line = history.sort((a, b) => a.period.localeCompare(b.period)).map(point => `${point.period}:${point.amount}`).join(',');
  const next = body.includes('bill_history:')
    ? body.replace(/bill_history:\s*"[^"]*"/, `bill_history: "${line}"`)
    : body.replace(/^---\r?\n/, `---\nbill_history: "${line}"\n`);
  return enteredBill(next) === typed ? next : body;
}

export function cardFromFields(recordName: string, fields: FieldBag | undefined): CloudCard | undefined {
  const lane = typeof fields?.lane?.value === 'string' ? fields.lane.value : '';
  if (!lane) return;
  const board = fields?.board?.value;
  const boardId = board && typeof board === 'object' && 'recordName' in board ? String((board as { recordName?: string }).recordName ?? '') : '';
  return {
    id: recordName,
    boardId,
    lane,
    title: typeof fields?.title?.value === 'string' ? fields.title.value : 'task',
    text: typeof fields?.text?.value === 'string' ? fields.text.value : '',
    order: fieldNumber(fields?.order?.value, 0),
    rev: fieldNumber(fields?.rev?.value, 1),
  };
}

export function appearanceRecord(value: Appearance): { recordName: string; recordType: string; fields: Record<string, CloudValue> } {
  return {
    recordName: appearanceFieldsID,
    recordType: 'Appearance',
    fields: {
      themeID: { value: value.themeID },
      fontName: { value: value.fontName },
      fontSize: { value: value.fontSize, type: 'DOUBLE' },
      lineSpacing: { value: value.lineSpacing, type: 'DOUBLE' },
      customThemes: { value: JSON.stringify(value.customThemes ?? []) },
      folderIcons: { value: JSON.stringify(value.folderIcons ?? {}) },
    },
  };
}

export function folderRecords(value: Appearance): { recordName: string; recordType: string; fields: Record<string, CloudValue> }[] {
  const integration = new Set(value.integrationFolders ?? []);
  const names = [...new Set([...(value.userFolders ?? []), ...integration, ...Object.keys(value.folderIcons ?? {})])];
  return names.map((name, index) => ({
    recordName: name,
    recordType: 'Folder',
    fields: {
      name: { value: name },
      icon: { value: value.folderIcons?.[name] ?? '' },
      order: { value: index, type: 'DOUBLE' },
      kind: { value: integration.has(name) ? 'integration' : 'user' },
    },
  }));
}

export function hostTokenRecord(host: string, origin: string, token: string, modified: number): { recordName: string; recordType: string; fields: Record<string, CloudValue> } {
  return {
    recordName: host === 'github' ? 'github' : `gitlab:${origin}`,
    recordType: 'HostToken',
    fields: {
      host: { value: host },
      origin: { value: host === 'github' ? '' : origin },
      token: { value: token },
      modified: { value: modified },
    },
  };
}

export function clipboardRecord(id: string, text: string, at: number): { recordName: string; recordType: string; fields: Record<string, CloudValue> } {
  return {
    recordName: id,
    recordType: 'ClipboardItem',
    fields: { text: { value: text }, at: { value: at }, removed: { value: 0 } },
  };
}

export function billRecord(book: { url?: { value: string; modified: number }; token?: { value: string; modified: number }; enabled?: { value: string; modified: number } }): { recordName: string; recordType: string; fields: Record<string, CloudValue> } {
  return {
    recordName: billFieldsID,
    recordType: 'BillBridge',
    fields: {
      url: { value: book.url?.value ?? '' },
      token: { value: book.token?.value ?? '' },
      enabled: { value: book.enabled?.value === 'yes' ? 1 : 0 },
      urlModified: { value: book.url?.modified ?? 0 },
      tokenModified: { value: book.token?.modified ?? 0 },
      enabledModified: { value: book.enabled?.modified ?? 0 },
    },
  };
}

export function statementFromFields(recordName: string, fields: FieldBag | undefined): CloudStatement | undefined {
  const period = typeof fields?.period?.value === 'string' ? fields.period.value : '';
  const amount = typeof fields?.amount?.value === 'number' ? fields.amount.value : Number.NaN;
  if (!/^\d{4}-\d{2}$/.test(period) || !Number.isFinite(amount)) return;
  const account = fields?.account?.value;
  const accountId = account && typeof account === 'object' && 'recordName' in account ? String((account as { recordName?: string }).recordName ?? '') : recordName.split(':')[0];
  const source = fields?.source?.value === 'entered' ? 'entered' : 'gmail';
  return { id: recordName, accountId, period, amount, source };
}
