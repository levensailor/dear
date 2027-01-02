// Fields and records from CLOUDKIT.md. The markdown body stays the document.
// Record names that would collide with an existing record use a distinct name.

import type { Appearance } from './appearance.ts';
import { billHistoryText, enteredBill, noteFromFields, parseBillHistory, repoFromNote, type Note } from './library.ts';
import { cardFields as cardFieldGroups, clean, validRank, type Card, type CardField } from './kanban/model.ts';
import {
  boardMarker as mapMarker, cleanColor, cleanLinkColor, cleanLinkWidth, cleanMarker, connectionFields as connectionFieldGroups, newConnection,
  newNodeTitle, nodeFields as nodeFieldGroups, positioned, type ConnectionField, type MapConnection, type MapNode, type NodeField,
} from './mindmap/model.ts';
import { cleanTitle } from './mindmap/text.ts';

export const notesZone = 'Notes';
export const nodeRecordType = 'MindMapNode';
export const connectionRecordType = 'MindMapConnection';
export const promptProjectType = 'PromptProject';
export const promptSecretType = 'PromptSecret';
export const noteRecordTypes = ['Note', 'Attachment', 'ExternalLink', 'KanbanCard', 'Statement', nodeRecordType, connectionRecordType, promptProjectType, promptSecretType];
export const appearanceFieldsID = 'Dear-Appearance-fields-v1';
export const billFieldsID = 'Dear-Bill-Bridge-fields-v1';

const roots: [RegExp, string][] = [
  [/^Skills(?: \d+)?$/, 'skill'],
  [/^GitHub(?: \d+)?$/, 'repo'],
  [/^GitLab(?: \d+)?$/, 'repo'],
  [/^Dev(?: \d+)?$/, 'dev'],
  [/^Accounts(?: \d+)?$/, 'account'],
  [/^Bookmarks(?: \d+)?$/, 'bookmark'],
  [/^Raindrop(?: \d+)?$/, 'bookmark'],
  [/^House(?: \d+)?$/, 'house'],
  [/^Top 10(?: \d+)?$/, 'topten'],
  [/^Gifts(?: \d+)?$/, 'gift'],
  [/^Songs(?: \d+)?$/, 'song'],
  [/^Lightr(?: \d+)?$/, 'lightr'],
  [/^Inspiration(?: \d+)?$/, 'inspiration'],
  [/^Prompts(?: \d+)?$/, 'prompt'],
  [/^Readwise(?: \d+)?$/, 'readwise'],
];

export type CloudValue = { value: string | number | string[] | { recordName: string; zoneID?: { zoneName: string }; action?: string }; type?: string };

export function noteKind(path: string, body: string): string {
  if (body.includes('<!-- dear-kanban')) return 'kanban';
  if (body.includes(mapMarker)) return 'mindmap';
  if (body.includes('<!-- dear-repo')) return 'repo';
  if (body.includes('<!-- dear-raindrop ')) return 'bookmark';
  if (body.includes('<!-- dear-readwise ')) return 'readwise';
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

/** `created` and `updated` are the repository's dates the Mac writes, in milliseconds. The web never writes them. */
export type CloudLink = { noteId: string; host: string; fullName: string; hidden: boolean; kind: string; externalID: string; created?: number; updated?: number };

const timestamp = (value: unknown) => typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : undefined;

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
  const created = timestamp(fields?.created?.value);
  const updated = timestamp(fields?.updated?.value);
  return {
    ...(created ? { created } : {}),
    ...(updated ? { updated } : {}),
    noteId: noteId.toUpperCase(),
    host: typeof fields?.host?.value === 'string' ? fields.host.value : 'github',
    fullName,
    hidden: fields?.hidden?.value === 1 || fields?.hidden?.value === '1',
    kind: typeof fields?.kind?.value === 'string' ? fields.kind.value : 'repo',
    externalID: typeof fields?.externalID?.value === 'string' ? fields.externalID.value : '',
  };
}

export const cardRecordType = 'KanbanCard';

export type CloudPromptProject = { noteId: string; config: Record<string, unknown>; modified: number; tag?: string };
export type CloudPromptSecret = { noteId: string; path: string; value: string; modified: number; tag?: string };

export function promptProjectName(noteId: string): string {
  return `prompt-${noteId.toUpperCase()}`;
}

export function promptSecretName(noteId: string, path: string): string {
  return `prompt-secret-${noteId.toUpperCase()}-${path.replaceAll('.', '_')}`;
}

export function promptProjectFields(noteId: string, config: Record<string, unknown>, modified: number): Record<string, CloudValue> {
  return {
    note: reference(noteId.toUpperCase()),
    config: { value: JSON.stringify(config) },
    modified: { value: modified, type: 'TIMESTAMP' },
  };
}

export function promptSecretFields(noteId: string, path: string, value: string, modified: number): Record<string, CloudValue> {
  return {
    note: reference(noteId.toUpperCase()),
    path: { value: path },
    value: { value },
    modified: { value: modified, type: 'TIMESTAMP' },
  };
}

export function promptProjectFromFields(recordName: string, fields: Record<string, { value: unknown }> | undefined, tag?: string): CloudPromptProject | undefined {
  if (!recordName.startsWith('prompt-') || recordName.startsWith('prompt-secret-')) return;
  const note = fields?.note?.value;
  const noteId = note && typeof note === 'object' && 'recordName' in note ? String((note as { recordName?: string }).recordName ?? '') : recordName.slice('prompt-'.length);
  const raw = typeof fields?.config?.value === 'string' ? fields.config.value : '';
  let config: Record<string, unknown> = {};
  try { config = raw ? JSON.parse(raw) as Record<string, unknown> : {}; } catch { return; }
  const modified = typeof fields?.modified?.value === 'number' ? fields.modified.value : 0;
  return { noteId: noteId.toUpperCase(), config, modified, ...(tag ? { tag } : {}) };
}

export function promptSecretFromFields(recordName: string, fields: Record<string, { value: unknown }> | undefined, tag?: string): CloudPromptSecret | undefined {
  if (!recordName.startsWith('prompt-secret-')) return;
  const note = fields?.note?.value;
  const noteId = note && typeof note === 'object' && 'recordName' in note ? String((note as { recordName?: string }).recordName ?? '') : '';
  const path = typeof fields?.path?.value === 'string' ? fields.path.value : '';
  if (!noteId || !path) return;
  const modified = typeof fields?.modified?.value === 'number' ? fields.modified.value : 0;
  return { noteId: noteId.toUpperCase(), path, value: typeof fields?.value?.value === 'string' ? fields.value.value : '', modified, ...(tag ? { tag } : {}) };
}

/** A card record as read from iCloud, with the change tag an update must send. */
export type CloudCard = Card & { tag?: string };

/** The record fields for the card groups that changed. The board, revision, and modified time go with every write. */
export function cardFields(card: Card, groups: readonly CardField[] = cardFieldGroups): Record<string, CloudValue> {
  const fields: Record<string, CloudValue> = {
    board: reference(card.board),
    rev: { value: card.rev, type: 'INT64' },
    modified: { value: card.modified, type: 'TIMESTAMP' },
  };
  if (groups.includes('placement')) {
    fields.lane = { value: card.lane };
    fields.rank = { value: card.rank };
  }
  if (groups.includes('title')) fields.title = { value: card.title };
  if (groups.includes('text')) fields.text = { value: card.text };
  if (groups.includes('trashed')) fields.trashed = { value: card.trashed, type: 'INT64' };
  return fields;
}

export type CloudStatement = { id: string; accountId: string; period: string; amount: number; source: 'gmail' | 'entered' | 'plaid' };

export function statementsFromBody(accountId: string, body: string): CloudStatement[] {
  const plaid = new Set((body.match(/^plaid_months:[ \t]*"?([0-9,-]*)"?/m)?.[1] ?? '').split(',').filter(Boolean));
  return parseBillHistory(billHistoryText(body)).map(point => ({
    id: `${accountId}:${point.period}`,
    accountId,
    period: point.period,
    amount: Number(point.amount),
    source: plaid.has(point.period) ? 'plaid' as const : 'gmail' as const,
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

/** Adds a Gmail month the note does not already have. A Plaid month replaces that period. The typed bill is left as it is. */
export function applyStatements(body: string, rows: readonly CloudStatement[]): string {
  const typed = enteredBill(body);
  const history = parseBillHistory(billHistoryText(body));
  const known = new Map(history.map(point => [point.period, point.amount]));
  let changed = false;
  for (const row of rows) {
    if (row.amount < 0) continue;
    if (row.source === 'plaid') {
      if (known.get(row.period) !== row.amount.toFixed(2)) {
        known.set(row.period, row.amount.toFixed(2));
        changed = true;
      }
    } else if (row.source === 'gmail' && !known.has(row.period)) {
      known.set(row.period, row.amount.toFixed(2));
      changed = true;
    }
  }
  if (!changed) return body;
  const line = [...known.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([period, amount]) => `${period}:${amount}`).join(',');
  const next = body.includes('bill_history:')
    ? body.replace(/bill_history:\s*"[^"]*"/, `bill_history: "${line}"`)
    : body.replace(/^---\r?\n/, `---\nbill_history: "${line}"\n`);
  return enteredBill(next) === typed ? next : body;
}

function fieldNumber(value: unknown, fallback: number): number {
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  if (typeof value === 'string' && value.trim() && Number.isFinite(Number(value))) return Number(value);
  return fallback;
}

/** A card record from iCloud. A v1 record has no rank; the store settles it into its lane. */
export function cardFromFields(recordName: string, fields: FieldBag | undefined, tag?: string): CloudCard | undefined {
  const lane = typeof fields?.lane?.value === 'string' ? fields.lane.value : '';
  if (!lane) return;
  const board = fields?.board?.value;
  const boardId = board && typeof board === 'object' && 'recordName' in board ? String((board as { recordName?: string }).recordName ?? '') : '';
  const rank = typeof fields?.rank?.value === 'string' && validRank(fields.rank.value) ? fields.rank.value : '';
  return {
    id: recordName,
    board: boardId.toUpperCase(),
    lane,
    rank,
    title: typeof fields?.title?.value === 'string' && fields.title.value.trim() ? fields.title.value : 'task',
    text: typeof fields?.text?.value === 'string' ? fields.text.value : '',
    rev: fieldNumber(fields?.rev?.value, 1),
    trashed: fieldNumber(fields?.trashed?.value, 0),
    modified: fieldNumber(fields?.modified?.value, 0),
    ...(tag ? { tag } : {}),
  };
}

/** A node record as read from iCloud, with the change tag an update must send. */
export type CloudNode = MapNode & { tag?: string };

/** The record fields for the node groups that changed. The board, revision, and modified time go with every write. */
export function nodeFields(node: MapNode, groups: readonly NodeField[] = nodeFieldGroups): Record<string, CloudValue> {
  const fields: Record<string, CloudValue> = {
    board: reference(node.board),
    rev: { value: node.rev, type: 'INT64' },
    modified: { value: node.modified, type: 'TIMESTAMP' },
  };
  if (groups.includes('placement')) {
    fields.parent = { value: node.parent };
    fields.rank = { value: node.rank };
  }
  if (groups.includes('title')) fields.title = { value: node.title };
  if (groups.includes('collapsed')) fields.collapsed = { value: node.collapsed ? 1 : 0, type: 'INT64' };
  if (groups.includes('color')) fields.color = { value: node.color };
  if (groups.includes('trashed')) fields.trashed = { value: node.trashed, type: 'INT64' };
  if (groups.includes('position')) {
    fields.offsetX = { value: node.dx ?? 0, type: 'DOUBLE' };
    fields.offsetY = { value: node.dy ?? 0, type: 'DOUBLE' };
    fields.floating = { value: node.floating ? 1 : 0, type: 'INT64' };
  }
  return fields;
}

/** A node record from iCloud. A record without a board reference is not drawn. A record with no offset is laid out automatically. */
export function nodeFromFields(recordName: string, fields: FieldBag | undefined, tag?: string): CloudNode | undefined {
  const board = fields?.board?.value;
  const boardId = board && typeof board === 'object' && 'recordName' in board ? String((board as { recordName?: string }).recordName ?? '') : '';
  if (!boardId) return;
  const rank = typeof fields?.rank?.value === 'string' && validRank(fields.rank.value) ? fields.rank.value : '';
  const node: MapNode = {
    id: recordName,
    board: boardId.toUpperCase(),
    parent: typeof fields?.parent?.value === 'string' ? fields.parent.value : '',
    rank,
    title: typeof fields?.title?.value === 'string' ? (cleanTitle(fields.title.value) || newNodeTitle) : newNodeTitle,
    collapsed: fieldNumber(fields?.collapsed?.value, 0) !== 0,
    color: typeof fields?.color?.value === 'string' ? cleanColor(fields.color.value) : '',
    rev: fieldNumber(fields?.rev?.value, 1),
    trashed: fieldNumber(fields?.trashed?.value, 0),
    modified: fieldNumber(fields?.modified?.value, 0),
  };
  const placed = positioned(node, fieldNumber(fields?.offsetX?.value, 0), fieldNumber(fields?.offsetY?.value, 0), fieldNumber(fields?.floating?.value, 0) !== 0);
  return { ...placed, ...(tag ? { tag } : {}) };
}

/** A connection record as read from iCloud, with the change tag an update must send. */
export type CloudConnection = MapConnection & { tag?: string };

/** The record fields for the connection groups that changed. The board, revision, and modified time go with every write. */
export function connectionFields(link: MapConnection, groups: readonly ConnectionField[] = connectionFieldGroups): Record<string, CloudValue> {
  const fields: Record<string, CloudValue> = {
    board: reference(link.board),
    rev: { value: link.rev, type: 'INT64' },
    modified: { value: link.modified, type: 'TIMESTAMP' },
  };
  if (groups.includes('ends')) {
    fields.fromNode = { value: link.from };
    fields.toNode = { value: link.to };
  }
  if (groups.includes('title')) fields.title = { value: link.title };
  if (groups.includes('curve')) {
    fields.curveX = { value: link.curveX, type: 'DOUBLE' };
    fields.curveY = { value: link.curveY, type: 'DOUBLE' };
  }
  if (groups.includes('style')) {
    fields.startMarker = { value: link.startMarker };
    fields.endMarker = { value: link.endMarker };
    fields.lineWidth = { value: link.width, type: 'INT64' };
    fields.dashed = { value: link.dashed ? 1 : 0, type: 'INT64' };
    fields.color = { value: link.color };
  }
  if (groups.includes('trashed')) fields.trashed = { value: link.trashed, type: 'INT64' };
  return fields;
}

/** A connection record from iCloud. One without a board or both ends is not drawn; missing style fields take the defaults. */
export function connectionFromFields(recordName: string, fields: FieldBag | undefined, tag?: string): CloudConnection | undefined {
  const board = fields?.board?.value;
  const boardId = board && typeof board === 'object' && 'recordName' in board ? String((board as { recordName?: string }).recordName ?? '') : '';
  const from = typeof fields?.fromNode?.value === 'string' ? fields.fromNode.value : '';
  const to = typeof fields?.toNode?.value === 'string' ? fields.toNode.value : '';
  if (!boardId || !from || !to) return;
  const base = newConnection(boardId, from, to, 0, recordName);
  const link: MapConnection = {
    ...base,
    title: typeof fields?.title?.value === 'string' ? clean(fields.title.value) : '',
    curveX: fieldNumber(fields?.curveX?.value, 0),
    curveY: fieldNumber(fields?.curveY?.value, 0),
    startMarker: cleanMarker(typeof fields?.startMarker?.value === 'string' ? fields.startMarker.value : '', base.startMarker),
    endMarker: cleanMarker(typeof fields?.endMarker?.value === 'string' ? fields.endMarker.value : '', base.endMarker),
    width: fields?.lineWidth ? cleanLinkWidth(fieldNumber(fields.lineWidth.value, base.width)) : base.width,
    dashed: fields?.dashed ? fieldNumber(fields.dashed.value, 1) !== 0 : base.dashed,
    color: cleanLinkColor(typeof fields?.color?.value === 'string' ? fields.color.value : ''),
    rev: fieldNumber(fields?.rev?.value, 1),
    trashed: fieldNumber(fields?.trashed?.value, 0),
    modified: fieldNumber(fields?.modified?.value, 0),
  };
  return { ...link, ...(tag ? { tag } : {}) };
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

/** Readwise is stored with the host `readwise.io` and no origin. */
export function hostTokenRecord(host: string, origin: string, token: string, modified: number): { recordName: string; recordType: string; fields: Record<string, CloudValue> } {
  const single = host === 'github' || host === 'readwise';
  return {
    recordName: single ? host : `gitlab:${origin}`,
    recordType: 'HostToken',
    fields: {
      host: { value: host === 'readwise' ? 'readwise.io' : host },
      origin: { value: single ? '' : origin },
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
  const source = fields?.source?.value === 'entered' ? 'entered' : fields?.source?.value === 'plaid' ? 'plaid' : 'gmail';
  return { id: recordName, accountId, period, amount, source };
}
