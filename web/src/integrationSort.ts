import type { Note } from './library.ts';

/** Matches `IntegrationSort` in Dear/Integrations/Integrations.swift, in the same order. */
export const integrationSorts = [
  { id: 'lastUpdated', title: 'Last Updated' },
  { id: 'modified', title: 'Date Modified' },
  { id: 'created', title: 'Date Created' },
  { id: 'title', title: 'Title' },
] as const;
export type IntegrationSortID = typeof integrationSorts[number]['id'];

/** Matches `SortDirection` in Dear/Model/Theme.swift. */
export const sortDirections = [
  { id: 'newestFirst', title: 'Newest first' },
  { id: 'oldestFirst', title: 'Oldest first' },
] as const;
export type SortDirection = typeof sortDirections[number]['id'];

/** A folder's choice. No `ascending`: titles A to Z, dates in the default direction. */
export type FolderSort = { sort: IntegrationSortID; ascending?: boolean };
/** Dates from the note's ExternalLink record, in milliseconds. */
export type LinkDates = { created?: number; updated?: number };

type Jar = Pick<Storage, 'getItem' | 'setItem'> | undefined;

const directionKey = 'dear.sortDirection';
const folderSortKey = 'dear.integrationSorts';
const maxFolders = 200;

const isSort = (value: unknown): value is IntegrationSortID => integrationSorts.some(item => item.id === value);

export const sortTitle = (sort: IntegrationSortID) => integrationSorts.find(item => item.id === sort)?.title ?? 'Last Updated';

export function readSortDirection(jar: Jar): SortDirection {
  try { return jar?.getItem(directionKey) === 'oldestFirst' ? 'oldestFirst' : 'newestFirst'; } catch { return 'newestFirst'; }
}

export function saveSortDirection(jar: Jar, direction: SortDirection) {
  try { jar?.setItem(directionKey, direction); } catch { /* private mode keeps it for this tab */ }
}

export function readFolderSorts(jar: Jar): Record<string, FolderSort> {
  try {
    const raw = JSON.parse(jar?.getItem(folderSortKey) || '{}') as unknown;
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
    const sorts: Record<string, FolderSort> = {};
    for (const [folder, value] of Object.entries(raw).slice(0, maxFolders)) {
      if (!folder.trim() || folder.length > 200 || !value || typeof value !== 'object') continue;
      const { sort, ascending } = value as { sort?: unknown; ascending?: unknown };
      if (!isSort(sort)) continue;
      sorts[folder] = typeof ascending === 'boolean' ? { sort, ascending } : { sort };
    }
    return sorts;
  } catch { return {}; }
}

export function saveFolderSorts(jar: Jar, sorts: Record<string, FolderSort>) {
  try { jar?.setItem(folderSortKey, JSON.stringify(sorts)); } catch { /* private mode keeps it for this tab */ }
}

export const defaultFolderSort: FolderSort = { sort: 'lastUpdated' };

/** Titles default to A to Z; dates follow the default direction. */
export function isAscending(choice: FolderSort, direction: SortDirection): boolean {
  return choice.ascending ?? (choice.sort === 'title' ? true : direction === 'oldestFirst');
}

/** Labels for the two orders, as on the Mac: true is ascending. */
export function orderTitles(sort: IntegrationSortID): { ascending: string; descending: string } {
  return sort === 'title' ? { ascending: 'A to Z', descending: 'Z to A' } : { ascending: 'Oldest First', descending: 'Newest First' };
}

const titleOrder = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });

/** An integration folder's notes. Pinned notes stay on top, as on the Mac. */
export function sortIntegrationNotes(notes: readonly Note[], choice: FolderSort, direction: SortDirection, links: ReadonlyMap<string, LinkDates>): Note[] {
  const asc = isAscending(choice, direction);
  const date = (note: Note) => {
    const link = links.get(note.id.toUpperCase());
    if (choice.sort === 'lastUpdated') return link?.updated ?? note.modified;
    if (choice.sort === 'created') return link?.created ?? note.modified;
    return note.modified;
  };
  return notes
    .map(note => ({ note, pin: note.pinned, date: date(note) }))
    .sort((a, b) => {
      if (a.pin !== b.pin) return a.pin ? -1 : 1;
      if (choice.sort !== 'title' && a.date !== b.date) return asc ? a.date - b.date : b.date - a.date;
      const order = titleOrder.compare(a.note.title, b.note.title);
      return choice.sort === 'title' && !asc ? -order : order;
    })
    .map(item => item.note);
}

/** Every other list: pinned first, then by modified date in the default direction. */
export function sortByDirection(direction: SortDirection) {
  return (a: Note, b: Note) => Number(b.pinned) - Number(a.pinned) || (direction === 'oldestFirst' ? a.modified - b.modified : b.modified - a.modified);
}
