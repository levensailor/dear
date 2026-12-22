// Which GitHub and GitLab repositories get notes, chosen on the Mac, iPhone, or here. The private
// Dear-Repo-Selection-v1 record (DearAppearance payload) keeps one entry per integration folder. Each option
// and repository carries the time it was last chosen; the later choice wins and a tie keeps the iCloud copy.
// Same rules as `RepoSelection.swift`, checked against `shared/repo-selection-fixtures.json`.

import { errorCode, type PrivateDatabase } from './cloud.ts';
import { normalizeOrigin } from './hostTokens.ts';
import type { RemoteProject } from './hostProjects.ts';

export const repoSelectionID = 'Dear-Repo-Selection-v1';
const recordType = 'DearAppearance';
const maxPayload = 500_000;
const maxFolders = 30;
const maxRepos = 5_000;

export type Ownership = 'all' | 'personal' | 'team';
export type Stamped<T> = { value: T; modified: number };
export type RepoChoice = { on: boolean; modified: number };
export type SelectionEntry = {
  host: 'github' | 'gitlab';
  /** The GitLab server. Empty for GitHub. */
  origin: string;
  /** Missing: no device has said yet, so the default applies. */
  ownership?: Stamped<Ownership>;
  includeForks?: Stamped<boolean>;
  includeArchived?: Stamped<boolean>;
  autoInclude?: Stamped<boolean>;
  /** Repository ID to whether it has a note. A repository missing here follows autoInclude. */
  repos: Record<string, RepoChoice>;
};
export type SelectionBook = { folders: Record<string, SelectionEntry> };

/** The options a person sees and changes, with every repository's checkbox. */
export type SelectionDraft = { ownership: Ownership; includeForks: boolean; includeArchived: boolean; autoInclude: boolean; chosen: Set<string> };

const ownerships = new Set<Ownership>(['all', 'personal', 'team']);

export function emptyEntry(host: 'github' | 'gitlab', origin = ''): SelectionEntry {
  return { host, origin: host === 'gitlab' ? normalizeOrigin(origin) : '', repos: {} };
}

function mergeStamped<T extends { modified: number }>(local: T | undefined, remote: T | undefined): T | undefined {
  if (!local) return remote;
  if (!remote) return local;
  return local.modified > remote.modified ? local : remote;
}

/** Host and origin come from the side that knows what the folder is connected to. */
export function mergeEntry(local: SelectionEntry | undefined, remote: SelectionEntry | undefined): SelectionEntry | undefined {
  if (!local) return remote;
  if (!remote) return local;
  const entry: SelectionEntry = { host: local.host, origin: local.origin, repos: {} };
  const ownership = mergeStamped(local.ownership, remote.ownership);
  const includeForks = mergeStamped(local.includeForks, remote.includeForks);
  const includeArchived = mergeStamped(local.includeArchived, remote.includeArchived);
  const autoInclude = mergeStamped(local.autoInclude, remote.autoInclude);
  if (ownership) entry.ownership = ownership;
  if (includeForks) entry.includeForks = includeForks;
  if (includeArchived) entry.includeArchived = includeArchived;
  if (autoInclude) entry.autoInclude = autoInclude;
  for (const id of new Set([...Object.keys(local.repos), ...Object.keys(remote.repos)])) {
    const choice = mergeStamped(local.repos[id], remote.repos[id]);
    if (choice) entry.repos[id] = choice;
  }
  return entry;
}

function modified(value: unknown): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) throw new Error('Invalid repository selection');
  const when = Math.round(value);
  if (when < 0 || when > 1e15) throw new Error('Invalid repository selection');
  return when;
}

function stamped<T>(value: unknown, read: (raw: unknown) => T | undefined): Stamped<T> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid repository selection');
  const row = value as { value?: unknown; modified?: unknown };
  const parsed = read(row.value);
  if (parsed === undefined) throw new Error('Invalid repository selection');
  return { value: parsed, modified: modified(row.modified) };
}

const flag = (raw: unknown) => typeof raw === 'boolean' ? raw : undefined;

function validOrigin(origin: string): boolean {
  if (!origin.startsWith('https://') || origin.endsWith('/')) return false;
  try {
    const url = new URL(origin);
    return !!url.hostname && url.pathname === '/' && !url.search && !url.hash && !origin.slice(8).includes('/');
  } catch { return false; }
}

export function parseEntry(value: unknown): SelectionEntry {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid repository selection');
  const row = value as Record<string, unknown>;
  const host = row.host;
  const origin = row.origin;
  if (typeof origin !== 'string') throw new Error('Invalid repository selection');
  if (host === 'github') { if (origin) throw new Error('Invalid repository selection'); }
  else if (host === 'gitlab') { if (!validOrigin(origin)) throw new Error('Invalid repository selection'); }
  else throw new Error('Invalid repository selection');
  const entry: SelectionEntry = { host, origin, repos: {} };
  if (row.ownership !== undefined) entry.ownership = stamped(row.ownership, raw => typeof raw === 'string' && ownerships.has(raw as Ownership) ? raw as Ownership : undefined);
  if (row.includeForks !== undefined) entry.includeForks = stamped(row.includeForks, flag);
  if (row.includeArchived !== undefined) entry.includeArchived = stamped(row.includeArchived, flag);
  if (row.autoInclude !== undefined) entry.autoInclude = stamped(row.autoInclude, flag);
  if (!row.repos || typeof row.repos !== 'object' || Array.isArray(row.repos)) throw new Error('Invalid repository selection');
  const repos = Object.entries(row.repos);
  if (repos.length > maxRepos) throw new Error('Invalid repository selection');
  for (const [id, choice] of repos) {
    if (!/^\d{1,20}$/.test(id) || !choice || typeof choice !== 'object') throw new Error('Invalid repository selection');
    const item = choice as { on?: unknown; modified?: unknown };
    if (typeof item.on !== 'boolean') throw new Error('Invalid repository selection');
    entry.repos[id] = { on: item.on, modified: modified(item.modified) };
  }
  return entry;
}

export function parseSelectionBook(payload: string): SelectionBook {
  if (payload.length > maxPayload) throw new Error('Oversized repository selection');
  const value = JSON.parse(payload) as { folders?: unknown };
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid repository selection');
  if (!value.folders || typeof value.folders !== 'object' || Array.isArray(value.folders)) throw new Error('Invalid repository selection');
  const folders = Object.entries(value.folders);
  if (folders.length > maxFolders) throw new Error('Invalid repository selection');
  const book: SelectionBook = { folders: {} };
  for (const [folder, entry] of folders) {
    if (!folder || folder.length > 200 || folder.startsWith('_Trash')) throw new Error('Invalid repository selection');
    book.folders[folder] = parseEntry(entry);
  }
  return book;
}

function sorted<T>(record: Record<string, T>): Record<string, T> {
  return Object.fromEntries(Object.keys(record).sort().map(key => [key, record[key]]));
}

export function encodeSelectionBook(book: SelectionBook): string {
  const folders: Record<string, unknown> = {};
  for (const folder of Object.keys(book.folders).sort()) {
    const entry = book.folders[folder];
    const row: Record<string, unknown> = {};
    if (entry.autoInclude) row.autoInclude = { modified: entry.autoInclude.modified, value: entry.autoInclude.value };
    row.host = entry.host;
    if (entry.includeArchived) row.includeArchived = { modified: entry.includeArchived.modified, value: entry.includeArchived.value };
    if (entry.includeForks) row.includeForks = { modified: entry.includeForks.modified, value: entry.includeForks.value };
    row.origin = entry.origin;
    if (entry.ownership) row.ownership = { modified: entry.ownership.modified, value: entry.ownership.value };
    row.repos = sorted(Object.fromEntries(Object.entries(entry.repos).map(([id, choice]) => [id, { modified: choice.modified, on: choice.on }])));
    folders[folder] = row;
  }
  return JSON.stringify({ folders });
}

/** The entry a folder follows here. A GitLab entry for another server does not apply. */
export function selectionFor(book: SelectionBook | undefined, folder: string, host: 'github' | 'gitlab', origin = ''): SelectionEntry | undefined {
  const entry = book?.folders[folder];
  if (!entry || entry.host !== host) return;
  if (host === 'gitlab' && normalizeOrigin(entry.origin).toLowerCase() !== normalizeOrigin(origin).toLowerCase()) return;
  return entry;
}

export function draftFrom(entry: SelectionEntry | undefined, projects: readonly RemoteProject[]): SelectionDraft {
  return {
    ownership: entry?.ownership?.value ?? 'all',
    includeForks: entry?.includeForks?.value ?? true,
    includeArchived: entry?.includeArchived?.value ?? true,
    autoInclude: entry?.autoInclude?.value ?? true,
    chosen: new Set(projects.filter(project => isChosen(entry, project.id)).map(project => project.id)),
  };
}

export function isChosen(entry: SelectionEntry | undefined, id: string): boolean {
  return entry?.repos[id]?.on ?? entry?.autoInclude?.value ?? true;
}

/** Owned by the signed-in account, not an organization, group, or someone else. Same test as the Mac list. */
export function isPersonal(project: RemoteProject, account: string): boolean {
  if (!account || !project.owner) return false;
  if (project.host === 'gitlab' && project.ownerKind !== 'user') return false;
  return project.owner.toLowerCase() === account.toLowerCase();
}

/** The repositories the options offer, before the chosen subset. Same filter as `RepoSources.eligible`. */
export function eligibleProjects(projects: readonly RemoteProject[], options: Pick<SelectionDraft, 'ownership' | 'includeForks' | 'includeArchived'>, account: string): RemoteProject[] {
  return projects.filter(project => {
    if (!options.includeForks && project.fork) return false;
    if (!options.includeArchived && project.archived) return false;
    if (options.ownership === 'personal') return isPersonal(project, account);
    if (options.ownership === 'team') return !isPersonal(project, account);
    return true;
  });
}

/** The repositories that get a note. */
export function chosenProjects(projects: readonly RemoteProject[], entry: SelectionEntry | undefined, account: string): RemoteProject[] {
  return eligibleProjects(projects, draftFrom(entry, []), account).filter(project => isChosen(entry, project.id));
}

/** Options that need the account name to tell personal repositories apart. */
export function needsAccount(entry: SelectionEntry | undefined): boolean {
  return (entry?.ownership?.value ?? 'all') !== 'all';
}

/**
 * The entry after Save: changed options and changed checkboxes get `now`. When "add new automatically"
 * changes, the repositories on screen keep the checkbox they showed instead of following the new default.
 */
export function editedEntry(base: SelectionEntry | undefined, fallback: SelectionEntry, draft: SelectionDraft, projects: readonly RemoteProject[], now: number): SelectionEntry {
  const start = base ?? fallback;
  const entry: SelectionEntry = { ...start, repos: { ...start.repos } };
  const before = draftFrom(base, projects);
  if (draft.ownership !== before.ownership) entry.ownership = { value: draft.ownership, modified: now };
  if (draft.includeForks !== before.includeForks) entry.includeForks = { value: draft.includeForks, modified: now };
  if (draft.includeArchived !== before.includeArchived) entry.includeArchived = { value: draft.includeArchived, modified: now };
  if (draft.autoInclude !== before.autoInclude) entry.autoInclude = { value: draft.autoInclude, modified: now };
  for (const project of projects) {
    const on = draft.chosen.has(project.id);
    const recorded = start.repos[project.id];
    if (on !== before.chosen.has(project.id) || (!recorded && on !== draft.autoInclude)) entry.repos[project.id] = { on, modified: now };
  }
  return entry;
}

async function fetchBook(database: PrivateDatabase): Promise<{ book: SelectionBook; tag?: string } | undefined> {
  const result = await database.fetchRecords(repoSelectionID);
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (!record) return;
  const payload = record.fields?.payload?.value;
  if (typeof payload !== 'string') throw new Error('Invalid repository selection');
  return { book: parseSelectionBook(payload), tag: record.recordChangeTag };
}

/** The shared choices. A library that has none yet reads as an empty book, so every folder uses the defaults. */
export async function readRepoSelection(database: PrivateDatabase): Promise<SelectionBook> {
  try { return (await fetchBook(database))?.book ?? { folders: {} }; }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') return { folders: {} };
    throw error;
  }
}

/** Merges one folder's edited entry into the record. A save that raced another device reads again and retries. */
export async function saveRepoSelection(database: PrivateDatabase, folder: string, entry: SelectionEntry): Promise<SelectionBook> {
  for (let attempt = 0; ; attempt++) {
    let remote: { book: SelectionBook; tag?: string } | undefined;
    try { remote = await fetchBook(database); }
    catch (error) {
      if (errorCode(error) !== 'NOT_FOUND' && errorCode(error) !== 'UNKNOWN_ITEM') throw error;
    }
    const book: SelectionBook = { folders: { ...(remote?.book.folders ?? {}) } };
    book.folders[folder] = mergeEntry(entry, remote?.book.folders[folder])!;
    const payload = encodeSelectionBook(book);
    parseSelectionBook(payload);
    try {
      const result = await database.saveRecords({
        recordName: repoSelectionID,
        recordType,
        ...(remote?.tag ? { recordChangeTag: remote.tag } : {}),
        fields: { payload: { value: payload } },
      });
      const record = result.records?.[0];
      const failure = result.errors?.[0] ?? (record?.serverErrorCode ? record : undefined);
      if (failure) throw failure;
      return book;
    } catch (error) {
      const code = errorCode(error);
      if (attempt >= 2 || (code !== 'CONFLICT' && code !== 'SERVER_RECORD_CHANGED')) throw error;
    }
  }
}
