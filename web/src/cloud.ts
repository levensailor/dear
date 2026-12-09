import { noteFromFields, type Note } from './library.ts';
import { appearanceID, appearanceType, parseAppearance, type Appearance } from './appearance.ts';

type RecordData = { recordName: string; recordType?: string; recordChangeTag?: string; deleted?: boolean; fields?: Record<string, { value: unknown }>; serverErrorCode?: string };
type Zone = { records?: RecordData[]; errors?: unknown[]; moreComing?: boolean; syncToken?: string; serverErrorCode?: string };
type Changes = { zones?: Zone[]; hasErrors?: boolean; errors?: unknown[] };
type Records = { records?: RecordData[]; errors?: unknown[]; hasErrors?: boolean };
export type Database = { fetchRecordZoneChanges(options: { zoneID: { zoneName: string }; syncToken?: string; desiredRecordTypes: string[] }[]): Promise<Changes> };
export type PrivateDatabase = Database & { fetchRecords(ids: string): Promise<Records>; saveRecords(record: RecordData, options?: { zoneID: { zoneName: string } }): Promise<Records> };
type Identity = { userRecordName?: string };
type Container = {
  privateCloudDatabase: PrivateDatabase;
  setUpAuth(): Promise<Identity | null>;
  whenUserSignsIn(): Promise<Identity>;
  whenUserSignsOut(): Promise<unknown>;
};
type SDK = {
  configure(config: { containers: { containerIdentifier: string; environment: string; apiTokenAuth: { apiToken: string; persist: boolean } }[] }): void;
  getDefaultContainer(): Container;
};

export type Snapshot = { notes: Map<string, Note>; token?: string };
export const emptySnapshot = (): Snapshot => ({ notes: new Map() });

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
  return readAppearance(await database.saveRecords({ recordName: appearanceID, recordType: appearanceType,
    ...(tag ? { recordChangeTag: tag } : {}), fields: { payload: { value: payload } } }));
}

// Saves on top of the version the user edited; a newer server copy fails with CONFLICT instead of being overwritten.
export async function saveNote(database: PrivateDatabase, note: Note, body: string, modified = Date.now()): Promise<Note> {
  const result = await database.saveRecords({ recordName: note.id, recordType: 'Note', ...(note.changeTag ? { recordChangeTag: note.changeTag } : {}),
    fields: { path: { value: note.path }, body: { value: body }, modified: { value: modified }, pinned: { value: note.pinned ? 1 : 0 } } },
    { zoneID: { zoneName: 'Notes' } });
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (result.hasErrors || record?.recordName !== note.id || !record.recordChangeTag) throw new Error('Invalid CloudKit save response');
  return noteFromFields(note.id, note.path, body, modified, note.pinned, record.recordChangeTag);
}

export async function fetchNote(database: PrivateDatabase, id: string): Promise<Note | undefined> {
  const result = await database.fetchRecords(id);
  const record = result.records?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (result.errors?.[0]) throw result.errors[0];
  if (record?.serverErrorCode) throw record;
  const { path, body, modified, pinned } = record?.fields ?? {};
  if (!record || typeof path?.value !== 'string' || typeof body?.value !== 'string') throw new Error('Incomplete Dear note record');
  return noteFromFields(record.recordName, path.value, body.value, typeof modified?.value === 'number' ? modified.value : 0,
    pinned?.value === 1 || pinned?.value === '1', record.recordChangeTag);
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

export async function fetchNotes(database: Database, previous: Snapshot, signal: AbortSignal): Promise<Snapshot> {
  const notes = new Map(previous.notes);
  let token = previous.token;
  for (;;) {
    signal.throwIfAborted();
    const result = await database.fetchRecordZoneChanges([
      { zoneID: { zoneName: 'Notes' }, desiredRecordTypes: ['Note'], ...(token ? { syncToken: token } : {}) },
    ]);
    signal.throwIfAborted();
    const zone = result.zones?.[0];
    const failure = result.errors?.[0] ?? zone?.errors?.[0];
    if (failure) throw failure;
    if (zone?.serverErrorCode) throw zone;
    if (result.hasErrors || !zone || !Array.isArray(zone.records)) throw new Error('Invalid CloudKit zone response');
    for (const record of zone.records) {
      if (record.serverErrorCode) throw record;
      if (record.deleted) { notes.delete(record.recordName); continue; }
      if (record.recordType !== 'Note') continue;
      const { path, body, modified, pinned } = record.fields ?? {};
      if (!record.recordName || typeof path?.value !== 'string' || typeof body?.value !== 'string') {
        throw new Error('Incomplete Dear note record');
      }
      notes.set(record.recordName, noteFromFields(record.recordName, path.value, body.value,
        typeof modified?.value === 'number' && Number.isFinite(modified.value) ? modified.value : 0,
        pinned?.value === 1 || pinned?.value === '1', record.recordChangeTag));
    }
    if (!zone.moreComing) return { notes, token: zone.syncToken };
    if (!zone.syncToken || token === zone.syncToken) throw new Error('CloudKit cursor did not advance');
    token = zone.syncToken;
  }
}

export async function refreshNotes(database: Database, previous: Snapshot, signal: AbortSignal): Promise<Snapshot> {
  try { return await fetchNotes(database, previous, signal); }
  catch (error) {
    if (previous.token && errorCode(error) === 'CHANGE_TOKEN_EXPIRED') return fetchNotes(database, emptySnapshot(), signal);
    throw error;
  }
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
  sdk.configure({ containers: [{ containerIdentifier, environment, apiTokenAuth: { apiToken, persist: false } }] });
  return sdk.getDefaultContainer();
}
