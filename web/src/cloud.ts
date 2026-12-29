import { changedFields, mergeCard, type Card, type CardField } from './kanban/model.ts';
import { mergeBodies } from './kanban/model.ts';
import { catalogNote, noteFromFields, repoFromNote, splitTitleHeading, type Note } from './library.ts';
import { appearanceRecord, applyStatements, cardFields, cardFromFields, cardRecordType, connectionFields, connectionFromFields, connectionRecordType, folderRecords, linkFields, linkFromFields, linkRecordName, listedNote, nodeFields, nodeFromFields, nodeRecordType, noteKind, noteRecordTypes, noteSaveFields, promptProjectFromFields, promptProjectType, promptSecretFromFields, promptSecretType, statementFields, statementFromFields, statementsFromBody, notesZone, type CloudCard, type CloudConnection, type CloudLink, type CloudNode, type CloudPromptProject, type CloudPromptSecret, type CloudStatement, type CloudValue } from './cloudSchema.ts';
import { changedFields as changedNodeFields, changedLinkFields, mergeLink, mergeNode, type ConnectionField, type MapConnection, type MapNode, type NodeField } from './mindmap/model.ts';
import { appearanceID, appearanceType, parseAppearance, type Appearance } from './appearance.ts';
import { readwiseID } from './readwise.ts';

type RecordData = { recordName: string; recordType?: string; recordChangeTag?: string; deleted?: boolean; fields?: Record<string, { value: unknown }>; serverErrorCode?: string };
type Zone = { records?: RecordData[]; errors?: unknown[]; moreComing?: boolean; syncToken?: string; serverErrorCode?: string };
type Changes = { zones?: Zone[]; hasErrors?: boolean; errors?: unknown[] };
type Records = { records?: RecordData[]; errors?: unknown[]; hasErrors?: boolean };
export type Query = {
  recordType: string;
  sortBy?: { fieldName: string; ascending: boolean }[];
  filterBy?: { comparator: string; fieldName: string; fieldValue: { value: number; type?: string } }[];
};
export type Database = {
  fetchRecordZoneChanges(options: { zoneID: { zoneName: string }; syncToken?: string; desiredRecordTypes: string[]; desiredKeys?: string[] }[]): Promise<Changes>;
  performQuery?(query: Query, options?: { zoneID?: { zoneName: string }; resultsLimit?: number; desiredKeys?: string[] }): Promise<Records>;
};
export type PrivateDatabase = Database & {
  fetchRecords(ids: string | string[], options?: { zoneID?: { zoneName: string } | string }): Promise<Records>;
  saveRecords(record: RecordData, options?: { zoneID?: { zoneName: string } }): Promise<Records>;
  /** The same CloudKit JS `saveRecords`, called with an array and `atomic: false` so one stale record does not fail the rest. */
  saveRecordBatch?(records: RecordData[], options: { zoneID: { zoneName: string }; atomic: boolean }): Promise<Records>;
  deleteRecords?(records: { recordName: string; zoneID?: { zoneName: string } }[]): Promise<Records>;
};

/** CloudKit JS `saveRecords` also takes an array; this exposes that form for batched card writes. */
export function enableRecordBatch(database: PrivateDatabase) {
  const save = database.saveRecords as unknown as (records: RecordData[], options: object) => Promise<Records>;
  database.saveRecordBatch = (records, options) => save.call(database, records, options);
}
type Identity = { userRecordName?: string };
type Container = {
  privateCloudDatabase: PrivateDatabase;
  publicCloudDatabase: PrivateDatabase;
  setUpAuth(): Promise<Identity | null>;
  whenUserSignsIn(): Promise<Identity>;
  whenUserSignsOut(): Promise<unknown>;
};
type TokenStore = { putToken(id: string, value: string | null): void; getToken(id: string): string | null };
type SDK = {
  configure(config: { services?: { authTokenStore?: TokenStore }; containers: { containerIdentifier: string; environment: string; apiTokenAuth: { apiToken: string; persist: boolean } }[] }): void;
  getDefaultContainer(): Container;
};
type SessionJar = { getItem(key: string): string | null; setItem(key: string, value: string): void; removeItem(key: string): void };

export function cloudSessionStore(storage?: SessionJar | null): TokenStore {
  const memory = new Map<string, string>();
  const jar = storage === undefined ? browserStorage() : storage;
  const key = (id: string) => `dear.cksession.${id}`;
  return {
    putToken(id, value) {
      if (value == null) memory.delete(id);
      else memory.set(id, value);
      try {
        if (!jar) return;
        if (value == null) jar.removeItem(key(id));
        else jar.setItem(key(id), value);
      } catch { /* private mode keeps the memory copy for this tab */ }
    },
    getToken(id) {
      if (memory.has(id)) return memory.get(id) ?? null;
      try { return jar?.getItem(key(id)) ?? null; }
      catch { return null; }
    },
  };
}

function browserStorage(): SessionJar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

type CookieDocument = { cookie: string };

// CloudKit's own writer stores ckSession as `name=token; expires=...; <host>; path=`
// with no encoding. A token that contains ";" becomes extra cookies, and an expired
// one is sent again the next time the sign-in button is used.
export function clearLegacyCloudCookie(containerID: string, target?: CookieDocument, host = typeof location === 'undefined' ? '' : location.hostname) {
  const doc = target ?? (typeof document === 'undefined' ? undefined : document);
  if (!doc) return;
  const names = new Set<string>();
  if (containerID) names.add(containerID);
  for (const part of doc.cookie.split(';')) {
    const name = part.split('=')[0]?.trim();
    if (name) names.add(name);
  }
  for (const name of names) {
    for (const write of cookieExpiryWrites(name, host)) doc.cookie = write;
  }
}

function cookieExpiryWrites(name: string, host: string) {
  const expire = 'expires=Thu, 01 Jan 1970 00:00:00 GMT';
  const dotted = host.includes('.') ? host : '';
  const writes = [
    `${name}=; ${expire}; ${dotted}; path=`,
    `${name}=; ${expire}; path=/`,
    `${name}=; ${expire}`,
  ];
  if (dotted) {
    writes.push(`${name}=; ${expire}; path=/; domain=${dotted}`);
    writes.push(`${name}=; ${expire}; path=; domain=${dotted}`);
  }
  return writes;
}

const sessionStore = cloudSessionStore();
export function forgetCloudSession(containerID: string) {
  sessionStore.putToken(containerID, null);
  clearLegacyCloudCookie(containerID);
}

export function rememberCloudSession(containerID: string, token: string) {
  if (!containerID || !token) return;
  sessionStore.putToken(containerID, token);
}

// CloudKit treats every object posted to the page as the sign-in result. The Apple
// window posts one while it is still opening, before ckSession exists. That is not
// a finished attempt. SIGN_IN_FAILED is the popup reporting that sign-in ended.
export function cloudSessionFromMessage(data: unknown): string | undefined {
  if (!data || typeof data !== 'object') return;
  const token = (data as { ckSession?: unknown }).ckSession;
  return typeof token === 'string' && token ? token : undefined;
}

export function signInAttemptFinished(error: unknown): boolean {
  if (!error || typeof error !== 'object' || !('ckErrorCode' in error)) return false;
  return (error as { ckErrorCode?: unknown }).ckErrorCode === 'SIGN_IN_FAILED';
}

export type Snapshot = {
  notes: Map<string, Note>; token?: string; complete?: boolean; links?: Map<string, CloudLink>; cards?: Map<string, CloudCard>;
  nodes?: Map<string, CloudNode>; connections?: Map<string, CloudConnection>; statements?: Map<string, CloudStatement>;
  promptProjects?: Map<string, CloudPromptProject>; promptSecrets?: Map<string, CloudPromptSecret>;
};
export const emptySnapshot = (): Snapshot => ({ notes: new Map(), links: new Map(), cards: new Map(), nodes: new Map(), connections: new Map(), statements: new Map(), promptProjects: new Map(), promptSecrets: new Map() });
export type FetchOptions = { onPage?: (snapshot: Snapshot) => void | Promise<void>; onReset?: () => void; desiredKeys?: string[]; allowPartial?: boolean };

const noteShellKeys = ['path', 'modified', 'pinned', 'title', 'folder', 'kind', 'tags', 'trashed', 'snippet', 'repoHost', 'repoFullName'];
/**
 * The first read skips note bodies but must bring links, cards, and statements whole: the sync token it ends on only
 * returns later changes, so a companion left out here would never arrive. desiredKeys applies to every record type.
 */
const companionKeys = [
  'note', 'fullName', 'host', 'hidden', 'externalID', 'created', 'updated', 'board', 'lane', 'rank', 'text', 'rev', 'parent', 'collapsed',
  'color', 'offsetX', 'offsetY', 'floating', 'fromNode', 'toNode', 'curveX', 'curveY', 'startMarker', 'endMarker', 'lineWidth', 'dashed',
  'account', 'period', 'amount', 'source', 'config', 'path', 'value', 'modified',
];
/**
 * Record types an environment may not have yet, because the schema reaches Production only when it is deployed. A
 * zone read refused for one of them is read again without it, so notes keep loading.
 */
const optionalRecordTypes = new Set([nodeRecordType, connectionRecordType, promptProjectType, promptSecretType]);
const refusedTypeCodes = new Set(['BAD_REQUEST', 'INVALID_ARGUMENTS']);
const skippedTypes = new Set<string>();

/** The optional record types a refused zone read names, so only those are left out of the next read. */
export function refusedOptionalTypes(error: unknown): string[] {
  if (!refusedTypeCodes.has(errorCode(error)) || !error || typeof error !== 'object') return [];
  const detail = ['reason', 'message', 'serverErrorMessage'].map(key => (error as Record<string, unknown>)[key]).filter(item => typeof item === 'string').join(' ');
  return [...optionalRecordTypes].filter(type => detail.includes(type));
}

/** True when CloudKit refused a zone read because its reason names a record type this environment lacks. */
export function refusesOptionalType(error: unknown): boolean {
  return refusedOptionalTypes(error).length > 0;
}

/** Leaves the refused types out of later reads. False when there is nothing new to leave out, so the error stands. */
function skipRefused(error: unknown): boolean {
  const fresh = refusedOptionalTypes(error).filter(type => !skippedTypes.has(type));
  for (const type of fresh) skippedTypes.add(type);
  return fresh.length > 0;
}
const shellKeys = [...noteShellKeys, ...companionKeys.filter(key => !noteShellKeys.includes(key))];
const shellRecordTypes = noteRecordTypes.filter(type => type !== 'Attachment');

function isFatal(error: unknown) {
  return ['AUTHENTICATION_REQUIRED', 'NOT_AUTHENTICATED', 'AUTHENTICATION_FAILED', 'ZONE_NOT_FOUND'].includes(errorCode(error))
    || (error instanceof Error && error.name === 'AbortError');
}

function fieldsToNote(record: RecordData, allowPartial: boolean): Note {
  const { path, body, modified, pinned } = record.fields ?? {};
  if (!record.recordName || typeof path?.value !== 'string') throw new Error('Incomplete Dear note record');
  const modifiedAt = typeof modified?.value === 'number' && Number.isFinite(modified.value) ? modified.value : 0;
  const pinnedNote = pinned?.value === 1 || pinned?.value === '1';
  if (typeof body?.value === 'string') return listedNote(noteFromFields(record.recordName, path.value, body.value, modifiedAt, pinnedNote, record.recordChangeTag), record.fields);
  if (allowPartial) return listedNote(catalogNote(record.recordName, path.value, modifiedAt, pinnedNote, record.recordChangeTag), record.fields);
  throw new Error('Incomplete Dear note record');
}

const noteCollation = new Intl.Collator(undefined, { sensitivity: 'accent' });
const sameIdentity = (a: string, b: string) => a === b || noteCollation.compare(a, b) === 0;

function noteTitle(body: string) {
  const titled = body.replace(/^---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)/, '');
  return titled.split(/\r?\n/).find(line => line.trim())?.trim().replace(/^#+\s*/, '') ?? '';
}

const repoNames = new WeakMap<Note, string>();
/** GitHub and GitLab stamp this into the note. A link in ordinary writing is not a repository. */
function stampedRepoName(note: Note): string {
  const cached = repoNames.get(note);
  if (cached !== undefined) return cached;
  let name = '';
  if (!note.partial && note.body.includes('<!-- dear-repo')) {
    const stamp = repoFromNote(note.title, note.body);
    const fullName = stamp.fullName.trim().toLowerCase();
    if (fullName.includes('/')) name = `${stamp.host ?? 'github'}\0${fullName}`;
  }
  repoNames.set(note, name);
  return name;
}

/** A repository card whose Ideas, In progress, and Next sections are still empty. */
export function repoCardIsBlank(body: string): boolean {
  const parts = body.split(/\n## /);
  if (parts.length < 2) {
    const stripped = body
      .replace(/<!-- dear-repo \{[\s\S]*?\} -->/g, '')
      .replace(/^---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)/, '')
      .replace(/^#{1,6}[ \t]+.*$/gm, '')
      .replace(/^>[ \t]+.*$/gm, '')
      .replace(/<https?:\/\/[^>\s]+>/g, '');
    return stripped.trim() === '';
  }
  return parts.slice(1).every(section => section.replace(/^[^\n]*\n?/, '').replace(/<!--[\s\S]*?-->/g, '').trim() === '');
}

/** The card that has writing wins. Two untouched cards keep the earlier one. */
function preferRepo(current: Note, incoming: Note): Note {
  const currentBlank = repoCardIsBlank(current.body);
  const incomingBlank = repoCardIsBlank(incoming.body);
  if (currentBlank !== incomingBlank) return currentBlank ? incoming : current;
  if (incoming.modified !== current.modified) return incoming.modified < current.modified ? incoming : current;
  return incoming.id.localeCompare(current.id) < 0 ? incoming : current;
}

const noteRests = new WeakMap<Note, string>();
function noteRest(note: Note): string {
  const cached = noteRests.get(note);
  if (cached !== undefined) return cached;
  const rest = splitTitleHeading(note.body).rest.trim();
  noteRests.set(note, rest);
  return rest;
}

/** A cloud record that is a note this device already has: same file, the same text under a renamed title, or the same untouched repository. */
export function duplicateOf(notes: Iterable<Note>, incoming: Note): Note | undefined {
  const incomingRepo = stampedRepoName(incoming);
  for (const note of notes) {
    if (sameIdentity(note.id, incoming.id)) continue;
    if (sameIdentity(note.path, incoming.path)) return note;
    if (incomingRepo && stampedRepoName(note) === incomingRepo && (repoCardIsBlank(note.body) || repoCardIsBlank(incoming.body))) return note;
    if (note.partial || incoming.partial || note.folder !== incoming.folder) continue;
    const localRest = noteRest(note);
    if (localRest && localRest === noteRest(incoming) && noteTitle(note.body) !== noteTitle(incoming.body)) return note;
  }
  return;
}

/** Ids of untouched extra copies. The earliest card stays, and a card with writing stays. */
export function duplicateRepoIDs(notes: Iterable<Note>): string[] {
  const map = new Map<string, Note>();
  for (const note of notes) map.set(note.id, note);
  return collapseRepoCopies(map);
}

/** Drop untouched extra copies of a repository once their text has arrived. */
function collapseRepoCopies(notes: Map<string, Note>): string[] {
  const dropped: string[] = [];
  const groups = new Map<string, Note[]>();
  for (const note of notes.values()) {
    const key = stampedRepoName(note);
    if (!key) continue;
    const group = groups.get(key) ?? [];
    group.push(note);
    groups.set(key, group);
  }
  for (const group of groups.values()) {
    if (group.length < 2) continue;
    const blanks = group.filter(note => repoCardIsBlank(note.body));
    if (!blanks.length) continue;
    const written = group.some(note => !repoCardIsBlank(note.body));
    const keeper = written ? undefined : blanks.reduce((best, note) => preferRepo(best, note));
    for (const note of blanks) if (written || note.id !== keeper?.id) {
      notes.delete(note.id);
      dropped.push(note.id);
    }
  }
  return dropped;
}

/** Insert a cloud note only when this device does not already have it. A rename keeps the newer of the two. */
export function absorbNote(notes: Map<string, Note>, incoming: Note, merge: (current: Note, incoming: Note) => Note = (_current, next) => next) {
  const key = notes.has(incoming.id) ? incoming.id : Array.from(notes.keys()).find(id => sameIdentity(id, incoming.id));
  if (key !== undefined) {
    const current = notes.get(key)!;
    const board = !current.partial && !incoming.partial && current.body !== incoming.body ? mergeBodies(current.body, incoming.body) : undefined;
    const merged = board ? { ...(incoming.modified >= current.modified ? incoming : current), body: board, modified: Math.max(current.modified, incoming.modified) } : merge(current, incoming);
    if (key !== incoming.id) notes.delete(key);
    notes.set(incoming.id, merged);
    return;
  }
  const twin = duplicateOf(notes.values(), incoming);
  if (!twin) { notes.set(incoming.id, incoming); return; }
  const sameFile = sameIdentity(twin.path, incoming.path);
  if (!sameFile && stampedRepoName(twin) && stampedRepoName(twin) === stampedRepoName(incoming)) {
    const keep = preferRepo(twin, incoming);
    if (keep.id !== twin.id) {
      notes.delete(twin.id);
      notes.set(keep.id, keep);
    }
    return;
  }
  if (!incoming.partial && incoming.modified >= twin.modified) {
    notes.delete(twin.id);
    notes.set(incoming.id, incoming);
  }
}

/** A zone record replaces a save from this tab only when it is a later edit. A poll can still hold the copy this tab just saved over. */
export function zoneReplacesSave(remote: Note | undefined, saved: Note): boolean {
  return !!remote && !remote.partial && !!remote.changeTag && remote.changeTag !== saved.changeTag && remote.modified > saved.modified;
}

// Zone records win for path and dates. Loaded text fills a shell unless the server copy moved on.
export function overlayNotes(zone: Snapshot, loaded: Iterable<Note>, saved: Iterable<Note> = []): Map<string, Note> {
  // The zone reader has already absorbed these records. Rebuilding the library
  // by comparing every pair again here blocked input on each body batch.
  const notes = new Map(zone.notes);
  for (const note of loaded) {
    if (note.partial) continue;
    const current = notes.get(note.id);
    if (!current) {
      if (!zone.complete) absorbNote(notes, note);
      continue;
    }
    if (!current.partial) {
      if (current.changeTag && note.changeTag && current.changeTag !== note.changeTag) continue;
      if (note.modified >= current.modified) notes.set(note.id, note);
      continue;
    }
    if (current.changeTag && note.changeTag && current.changeTag !== note.changeTag) continue;
    notes.set(note.id, { ...note, path: current.path, folder: current.folder, modified: current.modified, pinned: current.pinned, ...(current.changeTag ? { changeTag: current.changeTag } : {}) });
  }
  for (const note of saved) {
    const current = notes.get(note.id);
    if (zoneReplacesSave(current, note)) continue;
    absorbNote(notes, note);
  }
  collapseRepoCopies(notes);
  return notes;
}

export type CloudAppearance = { value: Appearance; tag: string };
function readAppearance(result: Records): CloudAppearance {
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (result.hasErrors || record?.recordName !== appearanceID || !record.recordChangeTag || typeof record.fields?.payload?.value !== 'string') {
    throw new Error('Invalid CloudKit appearance response');
  }
  return { value: parseAppearance(record.fields.payload.value), tag: record.recordChangeTag };
}

export async function fetchAppearance(database: PrivateDatabase): Promise<CloudAppearance | undefined> {
  try { return readAppearance(await database.fetchRecords(appearanceID)); }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') return;
    throw error;
  }
}

export async function saveAppearance(database: PrivateDatabase, value: Appearance, tag?: string): Promise<CloudAppearance> {
  const payload = JSON.stringify(value);
  parseAppearance(payload);
  const saved = readAppearance(await database.saveRecords({ recordName: appearanceID, recordType: appearanceType,
    ...(tag ? { recordChangeTag: tag } : {}), fields: { payload: { value: payload } } }));
  await saveCompanion(database, appearanceRecord(value));
  for (const folder of folderRecords(value)) await saveCompanion(database, folder);
  return saved;
}

export type CompanionRecord = { recordName: string; recordType: string; recordChangeTag?: string; fields: Record<string, CloudValue> };

const staleWriteCodes = new Set(['EXISTS', 'CONFLICT']);
const companionAttempts = 3;

function recordFailure(result: Records, recordName: string): unknown {
  const record = result.records?.find(item => item.recordName === recordName) ?? result.records?.[0];
  if (record?.serverErrorCode) return record;
  return result.errors?.find(error => !error || typeof error !== 'object' || !('recordName' in error) || (error as { recordName?: unknown }).recordName === recordName) ?? result.errors?.[0];
}

async function currentChangeTag(database: PrivateDatabase, recordName: string, zone?: { zoneName: string }): Promise<string | undefined> {
  try {
    const result = await database.fetchRecords(recordName, zone ? { zoneID: zone } : undefined);
    const record = result.records?.find(item => item.recordName === recordName);
    return record && !record.serverErrorCode ? record.recordChangeTag : undefined;
  } catch {
    return undefined;
  }
}

function reportCompanion(record: CompanionRecord, code: string) {
  console.error(`Dear could not save ${record.recordType} ${record.recordName} to iCloud: ${code}`);
}

/**
 * CloudKit JS creates a record sent without a change tag and updates one sent with a tag. Creating a record
 * that exists fails with EXISTS and a stale tag fails with CONFLICT, so both read the current tag and update
 * only the fields sent. A failure is logged and returned as undefined, because the note itself already saved.
 */
export async function saveCompanion(database: PrivateDatabase, record: CompanionRecord, zone?: { zoneName: string }): Promise<RecordData | undefined> {
  let tag = record.recordChangeTag;
  for (let attempt = 1; attempt <= companionAttempts; attempt++) {
    const payload: RecordData = { recordName: record.recordName, recordType: record.recordType, fields: record.fields, ...(tag ? { recordChangeTag: tag } : {}) };
    let failure: unknown;
    try {
      const result = await database.saveRecords(payload, zone ? { zoneID: zone } : undefined);
      failure = recordFailure(result, record.recordName);
      if (!failure) return result.records?.find(item => item.recordName === record.recordName) ?? payload;
    } catch (error) {
      failure = error;
    }
    const code = errorCode(failure);
    if (!staleWriteCodes.has(code) || attempt === companionAttempts) {
      reportCompanion(record, code || 'UNKNOWN');
      return undefined;
    }
    tag = await currentChangeTag(database, record.recordName, zone);
  }
  return undefined;
}

export async function deleteCompanion(database: PrivateDatabase, recordName: string, zone: { zoneName: string }): Promise<boolean> {
  if (!database.deleteRecords) return false;
  try {
    const result = await database.deleteRecords([{ recordName, zoneID: zone }]);
    const code = errorCode(recordFailure(result, recordName));
    if (!code || code === 'NOT_FOUND' || code === 'UNKNOWN_ITEM') return true;
    console.error(`Dear could not delete ${recordName} from iCloud: ${code}`);
  } catch (error) {
    const code = errorCode(error);
    if (code === 'NOT_FOUND' || code === 'UNKNOWN_ITEM') return true;
    console.error(`Dear could not delete ${recordName} from iCloud: ${code || 'UNKNOWN'}`);
  }
  return false;
}

async function fetchCard(database: PrivateDatabase, id: string): Promise<CloudCard | undefined> {
  const result = await database.fetchRecords(id, { zoneID: { zoneName: notesZone } });
  const record = result.records?.find(item => item.recordName === id);
  if (!record || record.serverErrorCode) return undefined;
  return cardFromFields(record.recordName, record.fields, record.recordChangeTag);
}

export type CardSaveResult = { card: CloudCard } | { failed: string };

/**
 * Writes the changed groups of one card. A new card is created; a known card is updated with its change tag, which
 * leaves the other fields as the server has them. EXISTS or CONFLICT reads the server copy, lays this device's
 * changed groups over it, and updates with the server tag.
 */
export async function saveCard(database: PrivateDatabase, card: Card, groups: readonly CardField[], tag?: string): Promise<CardSaveResult> {
  let local = card;
  let send = groups;
  let base = tag;
  for (let attempt = 1; attempt <= companionAttempts; attempt++) {
    const payload: RecordData = { recordName: card.id, recordType: cardRecordType, fields: cardFields(local, send), ...(base ? { recordChangeTag: base } : {}) };
    let failure: unknown;
    try {
      const result = await database.saveRecords(payload, { zoneID: { zoneName: notesZone } });
      failure = recordFailure(result, card.id);
      if (!failure) {
        const saved = result.records?.find(item => item.recordName === card.id);
        const full = saved?.fields ? cardFromFields(card.id, saved.fields, saved.recordChangeTag) : undefined;
        return { card: full ?? { ...local, ...(saved?.recordChangeTag ? { tag: saved.recordChangeTag } : {}) } };
      }
    } catch (error) {
      failure = error;
    }
    const code = errorCode(failure);
    if (!staleWriteCodes.has(code) || attempt === companionAttempts) {
      console.error(`Dear could not save Kanban card ${card.id} to iCloud: ${code || 'UNKNOWN'}`);
      return { failed: code || 'UNKNOWN' };
    }
    let server: CloudCard | undefined;
    try { server = await fetchCard(database, card.id); } catch { server = undefined; }
    if (!server) {
      base = undefined;
      send = changedFields(undefined, local);
      continue;
    }
    local = { ...mergeCard(server, local, new Set(send)), rev: Math.max(server.rev + 1, card.rev) };
    send = [...new Set([...send, ...changedFields(server, local)])];
    base = server.tag;
  }
  return { failed: 'UNKNOWN' };
}

export type CardWrite = { card: Card; groups: readonly CardField[]; tag?: string };
const cardBatchLimit = 100;

/**
 * Saves many cards in one non-atomic request. A card the server refuses as stale is saved again on its own
 * through `saveCard`, which reads the server copy and merges.
 */
export async function saveCards(database: PrivateDatabase, writes: readonly CardWrite[]): Promise<Map<string, CardSaveResult>> {
  const results = new Map<string, CardSaveResult>();
  for (let start = 0; start < writes.length; start += cardBatchLimit) {
    const batch = writes.slice(start, start + cardBatchLimit);
    if (batch.length === 1 || !database.saveRecordBatch) {
      for (const write of batch) results.set(write.card.id, await saveCard(database, write.card, write.groups, write.tag));
      continue;
    }
    let response: Records | undefined;
    try {
      response = await database.saveRecordBatch(batch.map(write => ({
        recordName: write.card.id, recordType: cardRecordType, fields: cardFields(write.card, write.groups), ...(write.tag ? { recordChangeTag: write.tag } : {}),
      })), { zoneID: { zoneName: notesZone }, atomic: false });
    } catch {
      response = undefined;
    }
    for (const write of batch) {
      const failure = response ? recordFailure({ records: response.records?.filter(item => item.recordName === write.card.id), errors: response.errors?.filter(error => !!error && typeof error === 'object' && (error as { recordName?: unknown }).recordName === write.card.id) }, write.card.id) : 'retry';
      const saved = response?.records?.find(item => item.recordName === write.card.id && !item.serverErrorCode);
      if (!failure && saved) {
        const full = saved.fields ? cardFromFields(write.card.id, saved.fields, saved.recordChangeTag) : undefined;
        results.set(write.card.id, { card: full ?? { ...write.card, ...(saved.recordChangeTag ? { tag: saved.recordChangeTag } : {}) } });
      } else {
        results.set(write.card.id, await saveCard(database, write.card, write.groups, write.tag));
      }
    }
  }
  return results;
}

async function fetchNode(database: PrivateDatabase, id: string): Promise<CloudNode | undefined> {
  const result = await database.fetchRecords(id, { zoneID: { zoneName: notesZone } });
  const record = result.records?.find(item => item.recordName === id);
  if (!record || record.serverErrorCode) return undefined;
  return nodeFromFields(record.recordName, record.fields, record.recordChangeTag);
}

export type NodeSaveResult = { node: CloudNode } | { failed: string };

/**
 * Writes the changed groups of one mind map node, the same way `saveCard` writes a card: a stale tag reads the server
 * copy, lays this device's changed groups over it, and saves again.
 */
export async function saveNode(database: PrivateDatabase, node: MapNode, groups: readonly NodeField[], tag?: string): Promise<NodeSaveResult> {
  let local = node;
  let send = groups;
  let base = tag;
  for (let attempt = 1; attempt <= companionAttempts; attempt++) {
    const payload: RecordData = { recordName: node.id, recordType: nodeRecordType, fields: nodeFields(local, send), ...(base ? { recordChangeTag: base } : {}) };
    let failure: unknown;
    try {
      const result = await database.saveRecords(payload, { zoneID: { zoneName: notesZone } });
      failure = recordFailure(result, node.id);
      if (!failure) {
        const saved = result.records?.find(item => item.recordName === node.id);
        const full = saved?.fields ? nodeFromFields(node.id, saved.fields, saved.recordChangeTag) : undefined;
        return { node: full ?? { ...local, ...(saved?.recordChangeTag ? { tag: saved.recordChangeTag } : {}) } };
      }
    } catch (error) {
      failure = error;
    }
    const code = errorCode(failure);
    if (!staleWriteCodes.has(code) || attempt === companionAttempts) {
      console.error(`Dear could not save mind map node ${node.id} to iCloud: ${code || 'UNKNOWN'}`);
      return { failed: code || 'UNKNOWN' };
    }
    let server: CloudNode | undefined;
    try { server = await fetchNode(database, node.id); } catch { server = undefined; }
    if (!server) {
      base = undefined;
      send = changedNodeFields(undefined, local);
      continue;
    }
    local = { ...mergeNode(server, local, new Set(send)), rev: Math.max(server.rev + 1, node.rev) };
    send = [...new Set([...send, ...changedNodeFields(server, local)])];
    base = server.tag;
  }
  return { failed: 'UNKNOWN' };
}

export async function saveNodes(database: PrivateDatabase, writes: readonly { node: MapNode; groups: readonly NodeField[]; tag?: string }[]): Promise<Map<string, NodeSaveResult>> {
  const results = new Map<string, NodeSaveResult>();
  for (const write of writes) results.set(write.node.id, await saveNode(database, write.node, write.groups, write.tag));
  return results;
}

async function fetchConnection(database: PrivateDatabase, id: string): Promise<CloudConnection | undefined> {
  const result = await database.fetchRecords(id, { zoneID: { zoneName: notesZone } });
  const record = result.records?.find(item => item.recordName === id);
  if (!record || record.serverErrorCode) return undefined;
  return connectionFromFields(record.recordName, record.fields, record.recordChangeTag);
}

export type ConnectionSaveResult = { node: CloudConnection } | { failed: string };

/** Writes the changed groups of one mind map connection, the same way `saveNode` writes a node. */
export async function saveConnection(database: PrivateDatabase, link: MapConnection, groups: readonly ConnectionField[], tag?: string): Promise<ConnectionSaveResult> {
  let local = link;
  let send = groups;
  let base = tag;
  for (let attempt = 1; attempt <= companionAttempts; attempt++) {
    const payload: RecordData = { recordName: link.id, recordType: connectionRecordType, fields: connectionFields(local, send), ...(base ? { recordChangeTag: base } : {}) };
    let failure: unknown;
    try {
      const result = await database.saveRecords(payload, { zoneID: { zoneName: notesZone } });
      failure = recordFailure(result, link.id);
      if (!failure) {
        const saved = result.records?.find(item => item.recordName === link.id);
        const full = saved?.fields ? connectionFromFields(link.id, saved.fields, saved.recordChangeTag) : undefined;
        return { node: full ?? { ...local, ...(saved?.recordChangeTag ? { tag: saved.recordChangeTag } : {}) } };
      }
    } catch (error) {
      failure = error;
    }
    const code = errorCode(failure);
    if (!staleWriteCodes.has(code) || attempt === companionAttempts) {
      console.error(`Dear could not save mind map connection ${link.id} to iCloud: ${code || 'UNKNOWN'}`);
      return { failed: code || 'UNKNOWN' };
    }
    let server: CloudConnection | undefined;
    try { server = await fetchConnection(database, link.id); } catch { server = undefined; }
    if (!server) {
      base = undefined;
      send = changedLinkFields(undefined, local);
      continue;
    }
    local = { ...mergeLink(server, local, new Set(send)), rev: Math.max(server.rev + 1, link.rev) };
    send = [...new Set([...send, ...changedLinkFields(server, local)])];
    base = server.tag;
  }
  return { failed: 'UNKNOWN' };
}

export async function saveConnections(database: PrivateDatabase, writes: readonly { node: MapConnection; groups: readonly ConnectionField[]; tag?: string }[]): Promise<Map<string, ConnectionSaveResult>> {
  const results = new Map<string, ConnectionSaveResult>();
  for (const write of writes) results.set(write.node.id, await saveConnection(database, write.node, write.groups, write.tag));
  return results;
}

/** Deletes card records for good. Returns the ids that are gone. */
export async function deleteCards(database: PrivateDatabase, ids: readonly string[]): Promise<string[]> {
  const gone: string[] = [];
  for (const id of ids) if (await deleteCompanion(database, id, { zoneName: notesZone })) gone.push(id);
  return gone;
}

export async function saveNoteCompanions(database: PrivateDatabase, note: Note, body: string): Promise<void> {
  const kind = noteKind(note.path, body);
  const zone = { zoneName: 'Notes' };
  if (kind === 'repo' || kind === 'dev') {
    const stamp = repoFromNote(note.title, body);
    const fullName = kind === 'repo' ? stamp.fullName : (stamp.fullName || note.title);
    if (fullName) {
      const host = kind === 'dev' ? 'dev' : (stamp.host ?? 'github');
      await saveCompanion(database, {
        recordName: linkRecordName(note.id),
        recordType: 'ExternalLink',
        fields: linkFields({
          noteId: note.id, host, fullName, hidden: note.path.startsWith('_Trash/'),
          kind: kind === 'repo' ? (stamp.host === 'gitlab' ? 'gitlab' : 'github') : kind,
          externalID: stamp.fullName || note.id,
        }),
      }, zone);
    }
  }
  if (kind === 'readwise') {
    const id = readwiseID(body);
    if (id !== undefined) {
      await saveCompanion(database, {
        recordName: linkRecordName(note.id),
        recordType: 'ExternalLink',
        fields: linkFields({ noteId: note.id, host: 'readwise', fullName: `readwise/${id}`, hidden: note.path.startsWith('_Trash/'), kind: 'readwise', externalID: String(id) }),
      }, zone);
    }
  }
  if (kind === 'account') {
    for (const row of statementsFromBody(note.id, body)) {
      await saveCompanion(database, { recordName: row.id, recordType: 'Statement', fields: statementFields(row) }, zone);
    }
  }
}

// Saves on top of the version the user edited; a newer server copy fails with CONFLICT instead of being overwritten.
export async function saveNote(database: PrivateDatabase, note: Note, body: string, modified = Date.now()): Promise<Note> {
  const fields = noteSaveFields({ ...note, modified }, body);
  const result = await database.saveRecords({ recordName: note.id, recordType: 'Note', ...(note.changeTag ? { recordChangeTag: note.changeTag } : {}),
    fields },
    { zoneID: { zoneName: 'Notes' } });
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (result.hasErrors || record?.recordName !== note.id || !record.recordChangeTag) throw new Error('Invalid CloudKit save response');
  return listedNote(noteFromFields(note.id, note.path, body, modified, note.pinned, record.recordChangeTag), Object.fromEntries(Object.entries(fields).map(([key, field]) => [key, { value: field.value }])));
}

export async function deleteNote(database: PrivateDatabase, id: string): Promise<void> {
  if (!database.deleteRecords) throw new Error('CloudKit cannot delete records');
  const result = await database.deleteRecords([{ recordName: id, zoneID: { zoneName: 'Notes' } }]);
  const failure = result.errors?.[0] ?? result.records?.find(record => record.serverErrorCode);
  if (failure) throw failure;
}

export async function fetchNote(database: PrivateDatabase, id: string): Promise<Note | undefined> {
  const result = await database.fetchRecords(id, { zoneID: { zoneName: 'Notes' } });
  const record = result.records?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (result.errors?.[0]) throw result.errors[0];
  if (record?.serverErrorCode) throw record;
  if (!record) throw new Error('Incomplete Dear note record');
  return fieldsToNote(record, false);
}

export async function fetchNoteBodies(database: { fetchRecords(ids: string | string[], options?: { zoneID?: { zoneName: string } | string }): Promise<Records> }, ids: string[], signal: AbortSignal): Promise<Note[]> {
  if (!ids.length) return [];
  signal.throwIfAborted();
  const read = (result: Records) => {
    const notes: Note[] = [];
    for (const record of result.records ?? []) {
      if (record.serverErrorCode || record.deleted || (record.recordType && record.recordType !== 'Note')) continue;
      notes.push(fieldsToNote(record, false));
    }
    return notes;
  };
  try {
    const result = await database.fetchRecords(ids, { zoneID: { zoneName: 'Notes' } });
    signal.throwIfAborted();
    const notes = read(result);
    if (!notes.length && result.errors?.[0]) throw result.errors[0];
    return notes;
  } catch (error) {
    if (ids.length === 1 || signal.aborted || (error instanceof Error && error.name === 'AbortError')) throw error;
    const notes: Note[] = [];
    for (const id of ids) notes.push(...await fetchNoteBodies(database, [id], signal));
    return notes;
  }
}

export function errorCode(error: unknown): string {
  if (error && typeof error === 'object') {
    for (const key of ['serverErrorCode', 'ckErrorCode', 'code'] as const) {
      const code = (error as Partial<Record<typeof key, unknown>>)[key];
      if (typeof code === 'string' && /^[A-Z_]+$/.test(code)) return code;
    }
  }
  return '';
}

function groupByNote<T>(rows: Iterable<T>, noteId: (row: T) => string): Map<string, T[]> {
  const grouped = new Map<string, T[]>();
  for (const row of rows) {
    const id = noteId(row);
    const group = grouped.get(id);
    if (group) group.push(row);
    else grouped.set(id, [row]);
  }
  return grouped;
}

export async function fetchNotes(database: Database, previous: Snapshot, signal: AbortSignal, options?: FetchOptions): Promise<Snapshot> {
  const notes = new Map(previous.notes);
  const links = new Map(previous.links);
  const cards = new Map(previous.cards);
  const nodes = new Map(previous.nodes);
  const connections = new Map(previous.connections);
  const statements = new Map(previous.statements);
  const promptProjects = new Map(previous.promptProjects ?? []);
  const promptSecrets = new Map(previous.promptSecrets ?? []);
  let token = previous.token;
  const allowPartial = options?.allowPartial === true;
  const applyExtras = () => {
    for (const [id, rows] of groupByNote(statements.values(), row => row.accountId)) {
      const note = notes.get(id);
      if (!note?.body || note.partial) continue;
      const body = applyStatements(note.body, rows);
      if (body !== note.body) notes.set(id, { ...note, body });
    }
  };
  const publish = async (complete: boolean, pageToken = token) => {
    applyExtras();
    collapseRepoCopies(notes);
    await options?.onPage?.({ notes: new Map(notes), links: new Map(links), cards: new Map(cards), nodes: new Map(nodes), connections: new Map(connections), statements: new Map(statements), promptProjects: new Map(promptProjects), promptSecrets: new Map(promptSecrets), token: pageToken, complete });
  };
  for (;;) {
    signal.throwIfAborted();
    const types = (options?.desiredKeys ? shellRecordTypes : noteRecordTypes).filter(type => !skippedTypes.has(type));
    let result: Changes;
    try {
      result = await database.fetchRecordZoneChanges([
        { zoneID: { zoneName: 'Notes' }, desiredRecordTypes: types, ...(token ? { syncToken: token } : {}), ...(options?.desiredKeys ? { desiredKeys: options.desiredKeys } : {}) },
      ]);
    } catch (error) {
      if (!skipRefused(error)) throw error;
      continue;
    }
    signal.throwIfAborted();
    const zone = result.zones?.[0];
    const failure = result.errors?.[0] ?? zone?.errors?.[0];
    if (failure && skipRefused(failure)) continue;
    if (failure) throw failure;
    if (zone?.serverErrorCode) throw zone;
    if (result.hasErrors || !zone || !Array.isArray(zone.records)) throw new Error('Invalid CloudKit zone response');
    let applied = 0;
    for (const record of zone.records) {
      if (record.serverErrorCode) throw record;
      if (record.deleted) {
        notes.delete(record.recordName);
        links.delete(record.recordName);
        cards.delete(record.recordName);
        nodes.delete(record.recordName);
        connections.delete(record.recordName);
        statements.delete(record.recordName);
        promptProjects.delete(record.recordName);
        promptSecrets.delete(record.recordName);
        continue;
      }
      if (record.recordType === nodeRecordType) {
        const node = nodeFromFields(record.recordName, record.fields, record.recordChangeTag);
        if (node) nodes.set(record.recordName, node);
        continue;
      }
      if (record.recordType === connectionRecordType) {
        const link = connectionFromFields(record.recordName, record.fields, record.recordChangeTag);
        if (link) connections.set(record.recordName, link);
        continue;
      }
      if (record.recordType === 'ExternalLink') {
        const link = linkFromFields(record.recordName, record.fields);
        if (link) links.set(record.recordName, link);
        continue;
      }
      if (record.recordType === cardRecordType) {
        const card = cardFromFields(record.recordName, record.fields, record.recordChangeTag);
        if (card) cards.set(record.recordName, card);
        continue;
      }
      if (record.recordType === 'Statement') {
        const row = statementFromFields(record.recordName, record.fields);
        if (row) statements.set(record.recordName, row);
        continue;
      }
      if (record.recordType === promptProjectType) {
        const row = promptProjectFromFields(record.recordName, record.fields, record.recordChangeTag);
        if (row) promptProjects.set(record.recordName, row);
        continue;
      }
      if (record.recordType === promptSecretType) {
        const row = promptSecretFromFields(record.recordName, record.fields, record.recordChangeTag);
        if (row) promptSecrets.set(record.recordName, row);
        continue;
      }
      if (record.recordType !== 'Note') continue;
      const incoming = fieldsToNote(record, allowPartial);
      absorbNote(notes, incoming, (existing, incoming) => (
        !existing.partial && incoming.partial && (!incoming.changeTag || !existing.changeTag || incoming.changeTag === existing.changeTag)
          ? { ...existing, path: incoming.path, folder: incoming.folder, modified: incoming.modified, pinned: incoming.pinned, ...(incoming.changeTag ? { changeTag: incoming.changeTag } : {}) }
          : incoming
      ));
      applied++;
      if (applied % 40 === 0) {
        if (!token) await publish(false);
        await new Promise(resolve => setTimeout(resolve, 0));
        signal.throwIfAborted();
      }
    }
    if (!zone.moreComing) {
      applyExtras();
      collapseRepoCopies(notes);
      const done = { notes: new Map(notes), links: new Map(links), cards: new Map(cards), nodes: new Map(nodes), connections: new Map(connections), statements: new Map(statements), promptProjects: new Map(promptProjects), promptSecrets: new Map(promptSecrets), token: zone.syncToken, complete: true };
      await options?.onPage?.(done);
      return done;
    }
    if (!zone.syncToken || token === zone.syncToken) throw new Error('CloudKit cursor did not advance');
    token = zone.syncToken;
    await publish(false);
  }
}

export async function refreshNotes(database: Database, previous: Snapshot, signal: AbortSignal, options?: FetchOptions): Promise<Snapshot> {
  const resume = async (start: Snapshot) => {
    if (start.token) return fetchNotes(database, start, signal, options);
    let published = false;
    try {
      return await fetchNotes(database, start, signal, {
        ...options,
        desiredKeys: shellKeys,
        allowPartial: true,
        onPage: async page => { published = true; await options?.onPage?.(page); },
      });
    } catch (error) {
      if (published || signal.aborted || isFatal(error)) throw error;
      return fetchNotes(database, start, signal, options);
    }
  };
  try { return await resume(previous); }
  catch (error) {
    if (previous.token && errorCode(error) === 'CHANGE_TOKEN_EXPIRED') {
      options?.onReset?.();
      return resume(emptySnapshot());
    }
    throw error;
  }
}

// Pinned and recently modified notes, so the list can show useful text before the zone scan finishes.
export async function fetchRecentNotes(database: Database, signal: AbortSignal): Promise<Note[]> {
  if (!database.performQuery) return [];
  const found = new Map<string, Note>();
  const pull = async (query: Query, limit: number) => {
    signal.throwIfAborted();
    const result = await database.performQuery!(query, { zoneID: { zoneName: 'Notes' }, resultsLimit: limit, desiredKeys: ['path', 'body', 'modified', 'pinned', 'title', 'folder', 'kind', 'tags', 'trashed', 'snippet', 'repoHost', 'repoFullName'] });
    signal.throwIfAborted();
    if (result.errors?.[0] && !result.records?.length) throw result.errors[0];
    for (const record of result.records ?? []) {
      if (record.serverErrorCode || record.deleted || (record.recordType && record.recordType !== 'Note')) continue;
      try { found.set(record.recordName, fieldsToNote(record, false)); } catch { /* skip a malformed hit */ }
    }
  };
  let sorted = false;
  for (const fieldName of ['modified', 'modifiedTimestamp']) {
    try {
      await pull({ recordType: 'Note', sortBy: [{ fieldName, ascending: false }] }, 40);
      sorted = true;
      break;
    } catch (error) {
      if (signal.aborted || isFatal(error)) throw error;
    }
  }
  try {
    await pull({ recordType: 'Note', filterBy: [{ comparator: 'EQUALS', fieldName: 'pinned', fieldValue: { value: 1, type: 'INT64' } }] }, 80);
  } catch (error) {
    if (signal.aborted || isFatal(error)) throw error;
  }
  try {
    await pull({ recordType: 'Note', filterBy: [{ comparator: 'EQUALS', fieldName: 'trashed', fieldValue: { value: 0, type: 'INT64' } }] }, 40);
  } catch (error) {
    if (signal.aborted || isFatal(error)) throw error;
  }
  return sorted || found.size ? [...found.values()] : [];
}

export function cloudKitConfig(apiToken: string, environment: string, containerIdentifier: string) {
  return {
    services: { authTokenStore: sessionStore },
    containers: [{ containerIdentifier, environment, apiTokenAuth: { apiToken, persist: true } }],
  };
}

export async function connectCloud(apiToken: string, environment: string, containerIdentifier: string): Promise<Container> {
  if (environment !== 'development' && environment !== 'production') throw new Error('Invalid CloudKit environment');
  await new Promise<void>((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'https://cdn.apple-cloudkit.com/ck/2/cloudkit.js';
    script.onload = () => resolve();
    script.onerror = () => reject(new Error('CloudKit SDK unavailable'));
    document.head.append(script);
  });
  const sdk = (window as Window & { CloudKit?: SDK }).CloudKit;
  if (!sdk) throw new Error('CloudKit SDK unavailable');
  clearLegacyCloudCookie(containerIdentifier);
  sdk.configure(cloudKitConfig(apiToken, environment, containerIdentifier));
  return sdk.getDefaultContainer();
}
