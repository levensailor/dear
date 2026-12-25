import { clean, rankBetween, ranks, validRank } from '../kanban/model.ts';
import { compareTabs, defaultMapName, mapBody, orderedTabs, parseMap, type TabEntry } from './model.ts';

/**
 * One Mind Map integration holds several maps, each a map note in its folder, shown as tabs above the canvas. The Mac
 * and iPhone mirror this file in `Dear/Integrations/MindMap/MindMapTabs.swift`; `shared/mindmap-tabs-fixtures.json`
 * holds outputs both must produce. Tab order and the folder listing live in `model.ts`.
 */
export { closedMapsIn, compareTabs, mapTabsIn, orderedTabs, type MapTab, type TabEntry } from './model.ts';

const less = (a: string, b: string) => a < b;

/** The rank of a new tab, after every ranked map. */
export function newTabRank(entries: readonly TabEntry[]): string {
  const ranked = entries.filter(entry => validRank(entry.rank)).sort((a, b) => compareTabs(a, b, ''));
  return rankBetween(ranked.at(-1)?.rank ?? null, null);
}

/** The default name for a new map, numbered past the names already in use: Mind Map, Mind Map 2, and so on. */
export function newMapName(taken: readonly string[]): string {
  const used = new Set(taken.map(name => clean(name).toLowerCase()));
  if (!used.has(defaultMapName.toLowerCase())) return defaultMapName;
  let number = 2;
  while (used.has(`${defaultMapName} ${number}`.toLowerCase())) number++;
  return `${defaultMapName} ${number}`;
}

/**
 * The ranks to save so the tab `id` lands at `index` in the new order. Usually only the moved map changes; when a
 * neighbor has no rank, or two ranks tie, every map whose rank differs from a fresh sequence is saved.
 */
export function reorderedTabs(entries: readonly TabEntry[], primary: string, id: string, index: number): TabEntry[] {
  const order = orderedTabs(entries, primary);
  const from = order.findIndex(entry => entry.id === id);
  if (from < 0) return [];
  const rest = [...order];
  const [moved] = rest.splice(from, 1);
  const at = Math.min(Math.max(index, 0), rest.length);
  const next = [...rest];
  next.splice(at, 0, moved);
  if (next.every((entry, i) => entry.id === order[i].id)) return [];
  const before = at > 0 ? rest[at - 1] : undefined;
  const after = at < rest.length ? rest[at] : undefined;
  const tie = !!before && !!after && !less(before.rank, after.rank);
  if (rest.every(entry => validRank(entry.rank)) && !tie) return [{ id: moved.id, rank: rankBetween(before?.rank ?? null, after?.rank ?? null) }];
  const fresh = ranks(next.length);
  return next.flatMap((entry, i) => (entry.rank === fresh[i] ? [] : [{ id: entry.id, rank: fresh[i] }]));
}

/** The map note with this rank, or undefined when the body is not a map or already has it. */
export function rerankedMap(body: string, rank: string): string | undefined {
  const doc = parseMap(body);
  if (!doc || doc.rank === rank) return;
  return mapBody({ ...doc, rank });
}

/** The map note as it goes to the Trash, remembering the folder its tab was in. */
export function closedMap(body: string, home: string): string | undefined {
  const doc = parseMap(body);
  if (!doc) return;
  return mapBody({ ...doc, home: clean(home) });
}

/** The map note as it comes back from the Trash into its folder, no longer carrying that folder. */
export function reopenedMap(body: string): string | undefined {
  const doc = parseMap(body);
  if (!doc?.home) return;
  return mapBody({ ...doc, home: '' });
}

export type MergeMap = {
  id: string;
  folder: string;
  rank: string;
  home: string;
  trashed: boolean;
  modified: number;
};

export type MergeMove = { id: string; toFolder: string; rank: string };
export type MergeRehome = { id: string; home: string };
export type MergePlan = {
  primary: string;
  moves: MergeMove[];
  rehomes: MergeRehome[];
  removeFolders: string[];
};

const topFolder = (folder: string) => folder.split('/')[0] ?? '';

/**
 * Plans folding multiple Mind Map integrations into one primary integration's tabs.
 *
 * Primary selection rule (deterministic across all devices with no coordination):
 * 1. Folders that currently hold at least one active (non-trashed) map beat empty folders (including folders
 *    emptied remotely by another device). If no folder has active maps, folders referenced by trashed maps'
 *    `home` beat completely empty folders.
 * 2. Among candidates, the folder with the earliest `modified` timestamp among its maps wins.
 * 3. Ties break by folder name case-insensitively (`toLowerCase()`), then exact lexicographical order.
 *
 * Moved maps keep their note ids (so nodes and connections need no rewrite) and receive ranks after the primary's
 * existing tabs in the old sidebar order. Trashed maps stay in Trash and have their `home` updated to `primary`.
 */
export function planMindMapMerge(
  folders: readonly string[],
  maps: readonly MergeMap[],
  folderPrimaryIDs: Readonly<Record<string, string>> = {},
): MergePlan | undefined {
  const seen = new Set<string>();
  const ordered: string[] = [];
  const addFolder = (raw: string) => {
    const top = topFolder(raw);
    if (!top || top === '_Trash' || seen.has(top)) return;
    seen.add(top);
    ordered.push(top);
  };
  for (const f of folders) addFolder(f);
  const extra = new Set<string>();
  for (const m of maps) {
    const f = m.trashed ? topFolder(m.home) : topFolder(m.folder);
    if (f && f !== '_Trash' && !seen.has(f)) extra.add(f);
  }
  for (const f of [...extra].sort()) addFolder(f);
  if (ordered.length <= 1) return;

  const activeByFolder = new Map<string, MergeMap[]>();
  const trashedByHome = new Map<string, MergeMap[]>();
  for (const m of maps) {
    if (!m.trashed) {
      const f = topFolder(m.folder);
      const list = activeByFolder.get(f) ?? [];
      list.push(m);
      activeByFolder.set(f, list);
    } else {
      const h = topFolder(m.home);
      if (h) {
        const list = trashedByHome.get(h) ?? [];
        list.push(m);
        trashedByHome.set(h, list);
      }
    }
  }

  const withActive = ordered.filter(f => (activeByFolder.get(f)?.length ?? 0) > 0);
  const withTrashed = ordered.filter(f => (trashedByHome.get(f)?.length ?? 0) > 0);
  const candidates = withActive.length ? withActive : (withTrashed.length ? withTrashed : ordered);
  const useActive = withActive.length > 0;

  const oldestIn = (folder: string) => {
    const list = useActive ? (activeByFolder.get(folder) ?? []) : (trashedByHome.get(folder) ?? []);
    return list.reduce((min, m) => Math.min(min, m.modified), Infinity);
  };

  const primary = [...candidates].sort((a, b) => {
    const ao = oldestIn(a), bo = oldestIn(b);
    if (ao !== bo) return ao - bo;
    const al = a.toLowerCase(), bl = b.toLowerCase();
    if (al !== bl) return al < bl ? -1 : 1;
    return a === b ? 0 : a < b ? -1 : 1;
  })[0];

  const removeFolders = ordered.filter(f => f !== primary);
  const removedSet = new Set(removeFolders);

  const primaryRanked = (activeByFolder.get(primary) ?? [])
    .filter(m => validRank(m.rank))
    .sort((a, b) => compareTabs(a, b, ''));
  let lastRank: string | null = primaryRanked.at(-1)?.rank ?? null;

  const moves: MergeMove[] = [];
  for (const folder of removeFolders) {
    const folderMaps = activeByFolder.get(folder) ?? [];
    const tabOrder = orderedTabs(folderMaps.map(m => ({ id: m.id, rank: m.rank })), folderPrimaryIDs[folder] ?? '');
    for (const entry of tabOrder) {
      const nextRank = rankBetween(lastRank, null);
      moves.push({ id: entry.id, toFolder: primary, rank: nextRank });
      lastRank = nextRank;
    }
  }

  const rehomes: MergeRehome[] = maps
    .filter(m => m.trashed && removedSet.has(topFolder(m.home)))
    .sort((a, b) => {
      const au = a.id.toUpperCase(), bu = b.id.toUpperCase();
      return au === bu ? 0 : au < bu ? -1 : 1;
    })
    .map(m => ({ id: m.id, home: primary }));

  return { primary, moves, rehomes, removeFolders };
}
