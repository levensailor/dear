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
