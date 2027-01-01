import { byRank, clean, rankBetween, ranks, validRank } from '../kanban/model.ts';
import starter from '../../../shared/mindmap-starter.json' with { type: 'json' };
import { uuidV5 } from '../uuid.ts';
import { cleanTitle, plainSource, plainTitle, titleSize, toggleTitles, wrapAt, type Mark } from './text.ts';

/**
 * A mind map is one board note that holds its name, plus one MindMapNode record per node. The Mac and iPhone mirror
 * this file in `Dear/Integrations/MindMap/MindMapModel.swift`; `shared/mindmap-fixtures.json` holds the outputs both
 * must produce.
 */
export const boardMarker = '<!-- dear-mindmap ';
const markerEnd = ' -->';
export const defaultMapName = 'Mind Map';
export const newNodeTitle = 'Idea';
export const rootID = 'root';
export const trashRetentionMs = 30 * 24 * 60 * 60 * 1000;
const mapNamespace = '6d1f4a2b-8c3e-4b5a-9f60-7a8b9c0d1e2f';

/**
 * `rank` orders the map among its integration's tabs and is empty for a map saved before tabs. `home` is the folder a
 * closed map came from, so restoring it from the Trash brings its tab back; it is empty while the map is open. `label` is
 * the name as the map's center shows it, when that has styles or line breaks the plain name cannot hold.
 */
export type MapDoc = { name: string; version: number; rank?: string; home?: string; label?: string };

/**
 * One MindMapNode record. `title` is in the form `text.ts` reads, with line breaks and styles. `parent` is empty for a
 * main branch. `trashed` is 0 or the removal time in ms.
 * `dx` and `dy` move a node and its subtree away from its automatic slot; absent means automatic layout. A `floating`
 * node with no parent is a main node of its own beside the map name, and its `dx` and `dy` are where it sits.
 */
export type MapNode = {
  id: string; board: string; parent: string; rank: string; title: string;
  collapsed: boolean; color: string; rev: number; trashed: number; modified: number;
  dx?: number; dy?: number; floating?: boolean;
};
export type NodeField = 'placement' | 'title' | 'collapsed' | 'color' | 'trashed' | 'position';
export const nodeFields: readonly NodeField[] = ['placement', 'title', 'collapsed', 'color', 'trashed', 'position'];

/** A one-line node is `nodeHeight` tall and each more line adds `lineHeight`. The widest line holds `wrapAt` characters. */
export const layoutSpec = {
  nodeHeight: 34, rootHeight: 48, lineHeight: 16, rootLineHeight: 20, charWidth: 8, rootCharWidth: 10, paddingX: 28,
  minWidth: 72, maxWidth: 348, rootMaxWidth: 428, levelGap: 56, siblingGap: 14, wrapAt,
} as const;

/** A new main node sits this far below the map. */
export const mainNodeGap = 48;
/** A drag this close to the edge of the view scrolls it, up to `edgeScrollSpeed` pixels a frame (React Flow's auto-pan). */
export const edgeScrollMargin = 40;
export const edgeScrollSpeed = 15;
/** Bringing a node into view leaves this much room around it, zooming out no further than `minZoom`. */
export const revealPadding = 40;
export const minZoom = 0.2;

/** Main-branch colors, in branch order. A node's own `color` overrides it for that node and its subtree. */
export const palette = ['#E8590C', '#1C7ED6', '#2F9E44', '#AE3EC9', '#F08C00', '#0C8599', '#D6336C', '#5C7CFA'] as const;

// MARK: Board note

/** The same CloudKit note id on every client for one map folder. */
export function mapNoteID(folder: string): Promise<string> {
  return uuidV5(mapNamespace, `mindmap\0${folder.trim().toLowerCase()}`);
}

/** A starter node's id, fixed per map, so two clients seeding the same map write the same records. */
export function starterNodeID(board: string, key: string): Promise<string> {
  return uuidV5(mapNamespace, `mindmap-node\0${board.toUpperCase()}\0${key}`);
}

export function freshDoc(name: string): MapDoc {
  return { name: clean(name) || defaultMapName, version: 1 };
}

function heading(body: string): string {
  const line = body.split(/\r?\n/).find(item => /^#\s+\S/.test(item));
  return clean(line?.replace(/^#\s+/, '') ?? '') || defaultMapName;
}

/** The map name a label stands for: its text on one line. */
export function labelName(label: string): string {
  return clean(plainTitle(label));
}

/** A label worth keeping beside `name`: one that reads as that name and has something the name cannot hold. */
function keptLabel(label: unknown, name: string): string {
  const shown = typeof label === 'string' ? cleanTitle(label) : '';
  return shown && labelName(shown) === name && shown !== plainSource(name) ? shown : '';
}

/** What the map's center shows, in the form a node title has. */
export function mapLabel(doc: MapDoc): string {
  return doc.label || plainSource(doc.name);
}

export function parseMap(body: string): MapDoc | undefined {
  const start = body.indexOf(boardMarker);
  if (start < 0) return;
  const end = body.indexOf(markerEnd, start + boardMarker.length);
  if (end < 0) return;
  let raw: unknown;
  try { raw = JSON.parse(body.slice(start + boardMarker.length, end)); } catch { return; }
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return;
  const { v, rank, home, label } = raw as { v?: unknown; rank?: unknown; home?: unknown; label?: unknown };
  const name = heading(body);
  const shown = keptLabel(label, name);
  return {
    name,
    version: typeof v === 'number' && Number.isFinite(v) && v >= 1 ? Math.floor(v) : 1,
    rank: typeof rank === 'string' && validRank(rank) ? rank : '',
    home: typeof home === 'string' ? clean(home) : '',
    ...(shown ? { label: shown } : {}),
  };
}

/** A JSON string that cannot end the marker: quotes, backslashes, and line breaks are escaped, and so is every `>`. */
function jsonString(value: string): string {
  return `"${value.replace(/["\\>\n]/g, ch => (ch === '>' ? '\\u003e' : ch === '\n' ? '\\n' : `\\${ch}`))}"`;
}

/** The one canonical text for a map note, the same bytes on every client. */
export function mapBody(doc: MapDoc): string {
  let fields = `"v":${Math.max(1, doc.version)}`;
  if (doc.rank && validRank(doc.rank)) fields += `,"rank":"${doc.rank}"`;
  const home = clean(doc.home ?? '');
  if (home) fields += `,"home":${jsonString(home)}`;
  const name = clean(doc.name) || defaultMapName;
  const label = keptLabel(doc.label, name);
  if (label) fields += `,"label":${jsonString(label)}`;
  return `# ${name}\n\n${boardMarker}{${fields}}${markerEnd}\n`;
}

export function renameMap(body: string, name: string): string | undefined {
  const doc = parseMap(body);
  const label = clean(name);
  if (!doc || !label || label === doc.name) return;
  return mapBody({ ...doc, name: label });
}

/** The map note with a new center: the text with its styles and line breaks, and the plain name that goes with it. */
export function relabelMap(body: string, source: string): string | undefined {
  const doc = parseMap(body);
  const label = cleanTitle(source);
  const name = labelName(label);
  if (!doc || !name || label === mapLabel(doc)) return;
  return mapBody({ ...doc, name, label });
}

/** A map note is a board, not a note, so All Notes leaves it out, including before its body loads. */
export function isMapListing(note: { body: string; kind?: string }): boolean {
  return note.kind === 'mindmap' || note.body.includes(boardMarker);
}

export function isMap(body: string): boolean {
  return body.includes(boardMarker) && !!parseMap(body);
}

type FolderNote = { folder: string; body: string; path?: string; partial?: boolean };
const trashFolder = '_Trash';

function inTrash(note: FolderNote): boolean {
  return note.folder === trashFolder || note.folder.startsWith(`${trashFolder}/`) || !!note.path?.startsWith(`${trashFolder}/`);
}

const mapNotes = new WeakMap<FolderNote, boolean>();
function isMapNote(note: FolderNote): boolean {
  const cached = mapNotes.get(note);
  if (cached !== undefined) return cached;
  const map = !note.partial && isMap(note.body);
  mapNotes.set(note, map);
  return map;
}

export function mindMapRoots(notes: readonly FolderNote[]): string[] {
  const found = new Set<string>();
  for (const note of notes) {
    if (inTrash(note) || !isMapNote(note)) continue;
    const top = note.folder.split('/')[0];
    if (top) found.add(top);
  }
  return [...found].sort();
}

/**
 * A mind map folder holds at least one open map, or had its last tab closed: a map in the Trash that remembers this
 * folder keeps it a mind map, so the empty tab bar stays.
 */
export function isMindMapFolder(folder: string | undefined, notes: readonly FolderNote[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  if (top === trashFolder) return false;
  return notes.some(note => inTrash(note)
    ? isMapNote(note) && parseMap(note.body)?.home === top
    : (note.folder === top || note.folder.startsWith(`${top}/`)) && isMapNote(note));
}

/** A map as the tab bar orders it: its note id and its rank, empty for a map saved before tabs. */
export type TabEntry = { id: string; rank: string };

/**
 * Tab order. Maps from before tabs have no rank and come first, the folder's original map leading; ranked maps follow
 * by rank, then by id, so every client shows the same order. `web/src/mindmap/tabs.ts` holds the rest of the tab model.
 */
export function compareTabs(a: TabEntry, b: TabEntry, primary: string): number {
  const aRanked = validRank(a.rank), bRanked = validRank(b.rank);
  if (aRanked !== bRanked) return aRanked ? 1 : -1;
  const aID = a.id.toUpperCase(), bID = b.id.toUpperCase();
  if (!aRanked) {
    const key = primary.toUpperCase();
    if ((aID === key) !== (bID === key)) return aID === key ? -1 : 1;
  } else if (a.rank !== b.rank) {
    return a.rank < b.rank ? -1 : 1;
  }
  return aID === bID ? 0 : aID < bID ? -1 : 1;
}

export function orderedTabs<T extends TabEntry>(entries: readonly T[], primary: string): T[] {
  return [...entries].sort((a, b) => compareTabs(a, b, primary));
}

type ListedNote = FolderNote & { id: string; kind?: string; title?: string; modified?: number };
export type MapTab<T> = { id: string; rank: string; name: string; note: T };

function tab<T extends ListedNote>(note: T): MapTab<T> {
  const doc = note.partial ? undefined : parseMap(note.body);
  return { id: note.id, rank: doc?.rank ?? '', name: doc?.name ?? (clean(note.title ?? '') || defaultMapName), note };
}

/** The open maps in a folder, in tab order. A map whose body has not loaded yet shows its note title. */
export function mapTabsIn<T extends ListedNote>(notes: readonly T[], folder: string, primary = ''): MapTab<T>[] {
  const top = folder.split('/')[0];
  if (!top || top === trashFolder) return [];
  const maps = notes.filter(note => !inTrash(note) && (note.folder === top || note.folder.startsWith(`${top}/`)) && (isMapNote(note) || (!!note.partial && note.kind === 'mindmap')));
  return orderedTabs(maps.map(tab), primary);
}

/** Maps closed from this folder's tab bar and still in the Trash, the most recent first. */
export function closedMapsIn<T extends ListedNote>(notes: readonly T[], folder: string): MapTab<T>[] {
  const top = folder.split('/')[0];
  if (!top || top === trashFolder) return [];
  return notes.filter(note => inTrash(note) && isMapNote(note) && parseMap(note.body)?.home === top)
    .sort((a, b) => (b.modified ?? 0) - (a.modified ?? 0))
    .map(tab);
}

/** The map a folder leads with: its first tab. */
export function mapNoteIn<T extends ListedNote>(notes: readonly T[], folder: string, preferred?: string): T | undefined {
  return mapTabsIn(notes, folder, preferred ?? '')[0]?.note;
}

// MARK: Nodes

export function newID(): string {
  return crypto.randomUUID().toUpperCase();
}

const colorPattern = /^#[0-9A-Fa-f]{6}$/;

/** A `#RRGGBB` color in upper case, or an empty string for the branch color. */
export function cleanColor(value: string): string {
  return colorPattern.test(value) ? value.toUpperCase() : '';
}

export function newNode(board: string, parent: string, rank: string, title: string, now: number, id = newID()): MapNode {
  return { id, board: board.toUpperCase(), parent, rank, title: cleanTitle(title) || newNodeTitle, collapsed: false, color: '', rev: 1, trashed: 0, modified: now };
}

export type StarterEntry = { key: string; parent: string; title: string };
export const starterNodes: readonly StarterEntry[] = (starter as { nodes: StarterEntry[] }).nodes;

/** The sample branches a new map starts with. Ranks follow the starter order within each parent. */
export async function seedNodes(board: string, now: number, entries: readonly StarterEntry[] = starterNodes): Promise<MapNode[]> {
  const ids = new Map<string, string>();
  for (const entry of entries) ids.set(entry.key, await starterNodeID(board, entry.key));
  const groups = new Map<string, StarterEntry[]>();
  for (const entry of entries) groups.set(entry.parent, [...(groups.get(entry.parent) ?? []), entry]);
  const nodes: MapNode[] = [];
  for (const [parent, group] of groups) {
    const keys = ranks(group.length);
    group.forEach((entry, index) => nodes.push(newNode(board, parent ? ids.get(parent) ?? '' : '', keys[index], entry.title, now, ids.get(entry.key)!)));
  }
  const order = new Map(entries.map((entry, index) => [ids.get(entry.key)!, index]));
  return nodes.sort((a, b) => order.get(a.id)! - order.get(b.id)!);
}

export function toggleCollapsed(node: MapNode, now: number): MapNode {
  return { ...node, collapsed: !node.collapsed, rev: node.rev + 1, modified: now };
}

export function trashNode(node: MapNode, now: number): MapNode {
  return { ...node, trashed: now, rev: node.rev + 1, modified: now };
}

export function restoreNode(node: MapNode, now: number): MapNode {
  return { ...node, trashed: 0, rev: node.rev + 1, modified: now };
}

const finite = (value: number | undefined) => (typeof value === 'number' && Number.isFinite(value) ? value : 0);

/** The node with this position. Automatic values are left out, so a node that never moved keeps its old shape. */
export function positioned(node: MapNode, dx: number, dy: number, floating: boolean): MapNode {
  const { dx: _dx, dy: _dy, floating: _floating, ...rest } = node;
  const x = finite(dx), y = finite(dy);
  return { ...rest, ...(x ? { dx: x } : {}), ...(y ? { dy: y } : {}), ...(floating ? { floating: true } : {}) };
}

export function hasPosition(node: MapNode): boolean {
  return finite(node.dx) !== 0 || finite(node.dy) !== 0 || !!node.floating;
}

function samePosition(a: MapNode, b: MapNode): boolean {
  return finite(a.dx) === finite(b.dx) && finite(a.dy) === finite(b.dy) && !!a.floating === !!b.floating;
}

/**
 * The groups a save sends. A new record leaves out an automatic position, so a map that never moves a node writes no
 * position fields and keeps saving where those fields are not deployed yet.
 */
export function changedFields(before: MapNode | undefined, after: MapNode): NodeField[] {
  if (!before) return nodeFields.filter(field => field !== 'position' || hasPosition(after));
  const fields: NodeField[] = [];
  if (before.board !== after.board || before.parent !== after.parent || before.rank !== after.rank) fields.push('placement');
  if (before.title !== after.title) fields.push('title');
  if (before.collapsed !== after.collapsed) fields.push('collapsed');
  if (before.color !== after.color) fields.push('color');
  if (before.trashed !== after.trashed) fields.push('trashed');
  if (!samePosition(before, after)) fields.push('position');
  return fields;
}

/** The server node with this device's unsent groups on top, so a fold here and a rename elsewhere both survive. */
export function mergeNode(server: MapNode, local: MapNode | undefined, dirty: ReadonlySet<NodeField>): MapNode {
  if (!local || !dirty.size) return server;
  let next = { ...server, rev: Math.max(server.rev, local.rev), modified: Math.max(server.modified, local.modified) };
  if (dirty.has('placement')) { next.board = local.board; next.parent = local.parent; next.rank = local.rank; }
  if (dirty.has('title')) next.title = local.title;
  if (dirty.has('collapsed')) next.collapsed = local.collapsed;
  if (dirty.has('color')) next.color = local.color;
  if (dirty.has('trashed')) next.trashed = local.trashed;
  if (dirty.has('position')) next = positioned(next, finite(local.dx), finite(local.dy), !!local.floating);
  return next;
}

export function expiredNodes(nodes: Iterable<MapNode>, now: number): MapNode[] {
  return [...nodes].filter(node => node.trashed > 0 && now - node.trashed > trashRetentionMs);
}

// MARK: Layout

export type LayoutNode = {
  id: string; title: string; parent: string; x: number; y: number; width: number; height: number;
  depth: number; side: -1 | 0 | 1; branch: number; color: string; collapsed: boolean; hidden: number; children: number;
};
export type LayoutEdge = { from: string; to: string; color: string; side: -1 | 1 };
export type Bounds = { minX: number; minY: number; maxX: number; maxY: number };
export type MapLayout = { nodes: LayoutNode[]; edges: LayoutEdge[]; bounds: Bounds };

/** A node's frame: as wide as its longest line, and taller by a line height for each line after the first. */
export function nodeSize(title: string, root = false): { width: number; height: number } {
  const s = layoutSpec;
  const { columns, lines } = titleSize(title);
  const width = columns * (root ? s.rootCharWidth : s.charWidth) + s.paddingX;
  return {
    width: Math.min(Math.max(width, s.minWidth), root ? s.rootMaxWidth : s.maxWidth),
    height: (root ? s.rootHeight : s.nodeHeight) + (lines - 1) * (root ? s.rootLineHeight : s.lineHeight),
  };
}

/**
 * Each live node's parent in the drawn tree. A node whose parent is missing or trashed becomes a main branch, and a
 * cycle is broken at its lowest id, so a bad sync never hides a node.
 */
export function effectiveParents(nodes: readonly MapNode[]): Map<string, string> {
  const live = new Map(nodes.filter(node => !node.trashed).map(node => [node.id, node]));
  const parent = new Map<string, string>();
  for (const node of live.values()) parent.set(node.id, node.parent && node.parent !== node.id && live.has(node.parent) ? node.parent : '');
  const reached = new Set<string>();
  const walk = (start: string) => {
    const queue = [start];
    while (queue.length) {
      const id = queue.shift()!;
      for (const [child, up] of parent) if (up === id && !reached.has(child)) { reached.add(child); queue.push(child); }
    }
  };
  walk('');
  for (;;) {
    const left = [...live.keys()].filter(id => !reached.has(id));
    if (!left.length) break;
    const pick = left.reduce((low, id) => (id < low ? id : low));
    parent.set(pick, '');
    reached.add(pick);
    walk(pick);
  }
  return parent;
}

/** Lays out a map. `title` is the center's text, in the form a node title has. */
export function layoutMap(title: string, nodes: readonly MapNode[]): MapLayout {
  const s = layoutSpec;
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  const kids = new Map<string, MapNode[]>();
  for (const node of live) {
    const up = parents.get(node.id) ?? '';
    kids.set(up, [...(kids.get(up) ?? []), node]);
  }
  for (const list of kids.values()) list.sort(byRank);
  const childrenOf = (id: string) => kids.get(id) ?? [];
  const descendants = (id: string): number => childrenOf(id).reduce((sum, child) => sum + 1 + descendants(child.id), 0);
  const open = (node: MapNode) => !node.collapsed || !childrenOf(node.id).length;
  const extent = new Map<string, number>();
  const measure = (node: MapNode): number => {
    const shown = open(node) ? childrenOf(node.id) : [];
    const block = shown.reduce((sum, child) => sum + measure(child), 0) + s.siblingGap * Math.max(0, shown.length - 1);
    const size = Math.max(nodeSize(node.title).height, block);
    extent.set(node.id, size);
    return size;
  };
  const tops = childrenOf('');
  const mains = tops.filter(node => !node.floating);
  const floats = tops.filter(node => node.floating);
  for (const node of tops) measure(node);
  const label = plainTitle(title) ? title : defaultMapName;
  const root = nodeSize(label, true);
  const out: LayoutNode[] = [{ id: rootID, title: label, parent: '', x: 0, y: 0, width: root.width, height: root.height, depth: 0, side: 0, branch: -1, color: '', collapsed: false, hidden: 0, children: mains.length }];
  const edges: LayoutEdge[] = [];
  const colorOf = (node: MapNode, inherited: string) => cleanColor(node.color) || inherited;
  const place = (node: MapNode, parentID: string, parentX: number, parentWidth: number, slotY: number, side: 1 | -1, depth: number, branch: number, inherited: string) => {
    const { width, height } = nodeSize(node.title);
    const x = parentX + side * (parentWidth / 2 + s.levelGap + width / 2) + finite(node.dx);
    const y = slotY + finite(node.dy);
    const color = colorOf(node, inherited);
    const all = childrenOf(node.id);
    const folded = !open(node);
    out.push({ id: node.id, title: node.title, parent: parentID, x, y, width, height, depth, side, branch, color, collapsed: folded, hidden: folded ? descendants(node.id) : 0, children: all.length });
    edges.push({ from: parentID, to: node.id, color, side });
    if (folded) return;
    stack(all, node.id, x, width, y, side, depth + 1, branch, color);
  };
  const stack = (list: readonly MapNode[], parentID: string, parentX: number, parentWidth: number, centerY: number, side: 1 | -1, depth: number, branch: number, inherited: string) => {
    const total = list.reduce((sum, node) => sum + extent.get(node.id)!, 0) + s.siblingGap * Math.max(0, list.length - 1);
    let cursor = centerY - total / 2;
    for (const node of list) {
      const size = extent.get(node.id)!;
      place(node, parentID, parentX, parentWidth, cursor + size / 2, side, depth, branch, inherited);
      cursor += size + s.siblingGap;
    }
  };
  /** A main node's branches, the first half on its right and the rest on its left, each colored by branch order. */
  const spread = (list: readonly MapNode[], parentID: string, centerX: number, centerY: number, parentWidth: number, own: string) => {
    const rightCount = Math.ceil(list.length / 2);
    const sides: [MapNode[], 1 | -1, number][] = [[list.slice(0, rightCount), 1, 0], [list.slice(rightCount), -1, rightCount]];
    for (const [group, side, offset] of sides) {
      const total = group.reduce((sum, node) => sum + extent.get(node.id)!, 0) + s.siblingGap * Math.max(0, group.length - 1);
      let cursor = centerY - total / 2;
      group.forEach((node, index) => {
        const size = extent.get(node.id)!;
        const branch = offset + index;
        place(node, parentID, centerX, parentWidth, cursor + size / 2, side, 1, branch, own || palette[branch % palette.length]);
        cursor += size + s.siblingGap;
      });
    }
  };
  spread(mains, rootID, 0, 0, root.width, '');
  for (const main of floats) {
    const { width, height } = nodeSize(main.title, true);
    const x = finite(main.dx), y = finite(main.dy);
    const color = cleanColor(main.color);
    const all = childrenOf(main.id);
    const folded = !open(main);
    out.push({ id: main.id, title: main.title, parent: '', x, y, width, height, depth: 0, side: 0, branch: -1, color, collapsed: folded, hidden: folded ? descendants(main.id) : 0, children: all.length });
    if (!folded) spread(all, main.id, x, y, width, color);
  }
  return { nodes: out, edges, bounds: boundsOf(out) };
}

export function boundsOf(nodes: readonly LayoutNode[]): Bounds {
  return nodes.reduce<Bounds>((box, node) => ({
    minX: Math.min(box.minX, node.x - node.width / 2), minY: Math.min(box.minY, node.y - node.height / 2),
    maxX: Math.max(box.maxX, node.x + node.width / 2), maxY: Math.max(box.maxY, node.y + node.height / 2),
  }), { minX: Infinity, minY: Infinity, maxX: -Infinity, maxY: -Infinity });
}

// MARK: Editing

export function renameNode(node: MapNode, title: string, now: number): MapNode | undefined {
  const next = cleanTitle(title);
  if (!next || next === cleanTitle(node.title)) return;
  return { ...node, title: next, rev: node.rev + 1, modified: now };
}

/**
 * Switches a style on the whole text of the chosen nodes, and of the map's center when `label` is given: on for all of
 * them, or off when every one already has it. Only what changed comes back.
 */
export function styleNodes(nodes: readonly MapNode[], ids: Iterable<string>, mark: Mark, now: number, label?: string): { nodes: MapNode[]; label?: string } {
  const wanted = new Set(ids);
  const chosen = nodes.filter(node => !node.trashed && wanted.has(node.id));
  const titles = toggleTitles([...chosen.map(node => node.title), ...(label === undefined ? [] : [label])], mark);
  const changed = chosen.flatMap((node, index) => (titles[index] === node.title ? [] : [bump(node, now, { title: titles[index] })]));
  const next = label === undefined ? undefined : titles[chosen.length];
  return { nodes: changed, ...(next !== undefined && next !== label ? { label: next } : {}) };
}

/** A node's children in rank order. The map name's children leave out floating main nodes. */
export function childrenOf(nodes: readonly MapNode[], parentID: string): MapNode[] {
  const target = parentID === rootID ? '' : parentID;
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  return live.filter(node => (parents.get(node.id) ?? '') === target && !(target === '' && node.floating)).sort(byRank);
}

/** Whether a node is drawn as a main node of its own rather than under a parent or the map name. */
export function isFloating(nodes: readonly MapNode[], id: string): boolean {
  const live = nodes.filter(node => !node.trashed);
  const node = live.find(item => item.id === id);
  return !!node?.floating && (effectiveParents(live).get(id) ?? '') === '';
}

export function descendantIDs(nodes: readonly MapNode[], id: string): Set<string> {
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  const kids = new Map<string, string[]>();
  for (const [child, up] of parents) kids.set(up, [...(kids.get(up) ?? []), child]);
  const out = new Set<string>();
  const queue = [...(kids.get(id) ?? [])];
  while (queue.length) {
    const next = queue.shift()!;
    if (out.has(next)) continue;
    out.add(next);
    for (const child of kids.get(next) ?? []) queue.push(child);
  }
  return out;
}

export function canReparent(nodes: readonly MapNode[], id: string, newParent: string): boolean {
  if (!id || id === rootID) return false;
  const target = newParent === rootID ? '' : newParent;
  if (target === id) return false;
  const live = nodes.filter(node => !node.trashed);
  const byID = new Map(live.map(node => [node.id, node]));
  if (!byID.has(id)) return false;
  if (target && !byID.has(target)) return false;
  const parents = effectiveParents(live);
  if ((parents.get(id) ?? '') === target && !(target === '' && byID.get(id)!.floating)) return false;
  if (target && descendantIDs(live, id).has(target)) return false;
  return true;
}

/**
 * Connects a node to a new parent in its automatic slot. `keepColor` is the color the node shows now; passing it
 * keeps that color instead of taking on the new branch's.
 */
export function reparentNode(nodes: readonly MapNode[], id: string, newParent: string, now: number, keepColor = ''): MapNode | undefined {
  if (!canReparent(nodes, id, newParent)) return;
  const target = newParent === rootID ? '' : newParent;
  const node = nodes.find(item => item.id === id && !item.trashed);
  if (!node) return;
  const siblings = childrenOf(nodes, target);
  const last = siblings[siblings.length - 1];
  const rank = rankBetween(last?.rank ?? null, null);
  const color = cleanColor(node.color) || cleanColor(keepColor);
  return positioned({ ...node, parent: target, rank, color, rev: node.rev + 1, modified: now }, 0, 0, false);
}

export function addChildNode(
  board: string, nodes: readonly MapNode[], parentID: string, now: number, title = newNodeTitle, id = newID(),
): { node: MapNode; unfolded?: MapNode } {
  const target = parentID === rootID ? '' : parentID;
  const siblings = childrenOf(nodes, target);
  const last = siblings[siblings.length - 1];
  const rank = rankBetween(last?.rank ?? null, null);
  const created = newNode(board, target, rank, title, now, id);
  const parent = target ? nodes.find(item => item.id === target && !item.trashed) : undefined;
  const unfolded = parent?.collapsed ? { ...parent, collapsed: false, rev: parent.rev + 1, modified: now } : undefined;
  return { node: created, unfolded };
}

export function addSiblingNode(
  board: string, nodes: readonly MapNode[], siblingID: string, now: number, title = newNodeTitle, id = newID(),
): MapNode {
  if (!siblingID || siblingID === rootID) return addChildNode(board, nodes, rootID, now, title, id).node;
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  if (!parents.has(siblingID)) return addChildNode(board, nodes, rootID, now, title, id).node;
  const parentID = parents.get(siblingID) ?? '';
  const siblings = childrenOf(live, parentID);
  const index = siblings.findIndex(item => item.id === siblingID);
  const before = index >= 0 ? siblings[index].rank : siblings[siblings.length - 1]?.rank ?? null;
  const after = index >= 0 && index + 1 < siblings.length ? siblings[index + 1].rank : null;
  const rank = rankBetween(before, after);
  return newNode(board, parentID, rank, title, now, id);
}

export function deleteSubtree(nodes: readonly MapNode[], id: string, now: number): MapNode[] {
  if (!id || id === rootID) return [];
  const live = nodes.filter(node => !node.trashed);
  const target = live.find(node => node.id === id);
  if (!target) return [];
  const desc = descendantIDs(live, id);
  const victims = [target, ...live.filter(node => desc.has(node.id))];
  return victims.map(node => trashNode(node, now));
}

function bump(node: MapNode, now: number, change: Partial<MapNode>): MapNode {
  return { ...node, ...change, rev: node.rev + 1, modified: now };
}

/** The siblings a node moves among: its parent's children, or for a main branch only the ones on its side of the root. */
function sideSiblings(live: readonly MapNode[], parentID: string, id: string): MapNode[] {
  const siblings = childrenOf(live, parentID);
  if (parentID) return siblings;
  const right = Math.ceil(siblings.length / 2);
  return siblings.findIndex(item => item.id === id) < right ? siblings.slice(0, right) : siblings.slice(right);
}

/** A new sibling ranked just above `siblingID`. */
export function addSiblingAboveNode(
  board: string, nodes: readonly MapNode[], siblingID: string, now: number, title = newNodeTitle, id = newID(),
): MapNode {
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  if (!siblingID || siblingID === rootID || !parents.has(siblingID)) return addChildNode(board, nodes, rootID, now, title, id).node;
  const parentID = parents.get(siblingID) ?? '';
  const siblings = childrenOf(live, parentID);
  const index = siblings.findIndex(item => item.id === siblingID);
  return newNode(board, parentID, rankBetween(siblings[index - 1]?.rank ?? null, siblings[index].rank), title, now, id);
}

/** A new node takes `id`'s place, and `id` becomes its only child. */
export function insertParentNode(
  board: string, nodes: readonly MapNode[], id: string, now: number, title = newNodeTitle, newNodeID = newID(),
): { node: MapNode; moved: MapNode } | undefined {
  if (!id || id === rootID) return;
  const live = nodes.filter(node => !node.trashed);
  const target = live.find(node => node.id === id);
  if (!target) return;
  const parentID = effectiveParents(live).get(id) ?? '';
  const created = newNode(board, parentID, target.rank, title, now, newNodeID);
  const moved = bump(target, now, { parent: created.id, rank: rankBetween(null, null) });
  if (!hasPosition(target)) return { node: created, moved };
  return { node: positioned(created, finite(target.dx), finite(target.dy), isFloating(live, id)), moved: positioned(moved, 0, 0, false) };
}

/** Moves a node one place up (-1) or down (1) among its siblings. A main branch stays on its side of the root. */
export function reorderNode(nodes: readonly MapNode[], id: string, direction: -1 | 1, now: number): MapNode | undefined {
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  if (!parents.has(id)) return;
  const parentID = parents.get(id) ?? '';
  const group = sideSiblings(live, parentID, id);
  const index = group.findIndex(item => item.id === id);
  const neighbor = group[index + direction];
  if (index < 0 || !neighbor) return;
  const all = childrenOf(live, parentID);
  const at = all.findIndex(item => item.id === neighbor.id);
  const rank = direction < 0
    ? rankBetween(all[at - 1]?.rank ?? null, neighbor.rank)
    : rankBetween(neighbor.rank, all[at + 1]?.rank ?? null);
  return bump(group[index], now, { rank });
}

/**
 * Command-Left or Right. Toward the root, a main branch crosses to the other side and a deeper node moves up a level,
 * just after its parent. Away from the root, a node becomes the last child of the sibling above it.
 */
export function shiftNode(
  nodes: readonly MapNode[], id: string, side: -1 | 1, direction: -1 | 1, now: number,
): { node: MapNode; unfolded?: MapNode } | undefined {
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  const node = live.find(item => item.id === id);
  if (!node || !parents.has(id)) return;
  const parentID = parents.get(id) ?? '';
  if (direction === side) {
    const group = sideSiblings(live, parentID, id);
    const above = group[group.findIndex(item => item.id === id) - 1];
    if (!above) return;
    const kids = childrenOf(live, above.id);
    const moved = bump(node, now, { parent: above.id, rank: rankBetween(kids[kids.length - 1]?.rank ?? null, null) });
    return { node: moved, unfolded: above.collapsed ? bump(above, now, { collapsed: false }) : undefined };
  }
  if (!parentID) {
    const others = childrenOf(live, '').filter(item => item.id !== id);
    if (!others.length) return;
    const rank = side > 0 ? rankBetween(others[others.length - 1].rank, null) : rankBetween(null, others[0].rank);
    return { node: bump(node, now, { rank }) };
  }
  const grand = parents.get(parentID) ?? '';
  const uncles = childrenOf(live, grand);
  const at = uncles.findIndex(item => item.id === parentID);
  return { node: bump(node, now, { parent: grand, rank: rankBetween(uncles[at].rank, uncles[at + 1]?.rank ?? null) }) };
}

/** Removes only `id`. Its children move up to its parent, in its place and in their order. */
export function deleteSingleNode(nodes: readonly MapNode[], id: string, now: number): MapNode[] {
  if (!id || id === rootID) return [];
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  const target = live.find(node => node.id === id);
  if (!target) return [];
  const parentID = parents.get(id) ?? '';
  const siblings = childrenOf(live, parentID);
  const index = siblings.findIndex(item => item.id === id);
  const after = siblings[index + 1]?.rank ?? null;
  let low = siblings[index - 1]?.rank ?? null;
  const moved = childrenOf(live, id).map(kid => {
    const rank = rankBetween(low, after);
    low = rank;
    return bump(kid, now, { parent: parentID, rank });
  });
  return [trashNode(target, now), ...moved];
}

/** Every selected node and everything under it, each once. */
export function deleteNodes(nodes: readonly MapNode[], ids: Iterable<string>, now: number): MapNode[] {
  const out = new Map<string, MapNode>();
  for (const id of ids) for (const node of deleteSubtree(nodes, id, now)) if (!out.has(node.id)) out.set(node.id, node);
  return [...out.values()];
}

/** Folds every selected branch when any is open, otherwise unfolds them all. Nodes without children are left alone. */
export function foldNodes(nodes: readonly MapNode[], ids: Iterable<string>, now: number): MapNode[] {
  const live = nodes.filter(node => !node.trashed);
  const parents = new Set(effectiveParents(live).values());
  const wanted = new Set(ids);
  const targets = live.filter(node => wanted.has(node.id) && parents.has(node.id));
  if (!targets.length) return [];
  const collapse = targets.some(node => !node.collapsed);
  return targets.filter(node => node.collapsed !== collapse).map(node => bump(node, now, { collapsed: collapse }));
}

// MARK: Position

/** Where a drawn node sits in automatic layout. A main node has no slot. */
export function nodeSlot(nodes: readonly MapNode[], layout: MapLayout, id: string): { x: number; y: number } | undefined {
  const item = layout.nodes.find(entry => entry.id === id);
  const node = nodes.find(entry => entry.id === id && !entry.trashed);
  if (!item || !node || item.depth === 0) return;
  return { x: item.x - finite(node.dx), y: item.y - finite(node.dy) };
}

/**
 * Drops a node with its center exactly at (x, y); its subtree follows. A main node goes wherever it is dropped. Only
 * Reset Position returns a node to automatic layout.
 */
export function moveNode(nodes: readonly MapNode[], layout: MapLayout, id: string, x: number, y: number, now: number): MapNode | undefined {
  const node = nodes.find(entry => entry.id === id && !entry.trashed);
  const item = layout.nodes.find(entry => entry.id === id);
  if (!node || !item || id === rootID) return;
  let next: MapNode;
  if (item.depth === 0) {
    next = positioned(node, Math.round(x), Math.round(y), true);
  } else {
    const slot = nodeSlot(nodes, layout, id)!;
    next = positioned(node, Math.round(x - slot.x), Math.round(y - slot.y), false);
  }
  if (samePosition(node, next)) return;
  return { ...next, rev: node.rev + 1, modified: now };
}

/**
 * Moving the map name by (dx, dy) moves every branch attached to it. The name stays at the origin, so the main nodes
 * of their own move the other way, and the view shifts by the returned whole-pixel amount to match.
 */
export function moveRoot(nodes: readonly MapNode[], dx: number, dy: number, now: number): { nodes: MapNode[]; dx: number; dy: number } {
  const x = Math.round(finite(dx)), y = Math.round(finite(dy));
  if (!x && !y) return { nodes: [], dx: 0, dy: 0 };
  const live = nodes.filter(node => !node.trashed);
  const shifted = live.filter(node => isFloating(live, node.id))
    .map(node => ({ ...positioned(node, finite(node.dx) - x, finite(node.dy) - y, true), rev: node.rev + 1, modified: now }));
  return { nodes: shifted, dx: x, dy: y };
}

/**
 * The drawn nodes that move with `id` while it is dragged: the node and everything drawn under it. For the map name
 * that is every branch attached to it, but not the main nodes of their own.
 */
export function dragSet(layout: MapLayout, id: string): Set<string> {
  const kids = new Map<string, string[]>();
  for (const node of layout.nodes) if (node.id !== rootID) kids.set(node.parent, [...(kids.get(node.parent) ?? []), node.id]);
  const out = new Set<string>(layout.nodes.some(node => node.id === id) ? [id] : []);
  const queue = [...out];
  while (queue.length) {
    for (const child of kids.get(queue.shift()!) ?? []) if (!out.has(child)) { out.add(child); queue.push(child); }
  }
  return out;
}

/** The layout as it looks mid-drag: `id` and its subtree shifted by (dx, dy), everything else where it was. */
export function dragPreview(layout: MapLayout, id: string, dx: number, dy: number): MapLayout {
  const moving = dragSet(layout, id);
  const nodes = layout.nodes.map(node => (moving.has(node.id) ? { ...node, x: node.x + dx, y: node.y + dy } : node));
  return { nodes, edges: layout.edges, bounds: boundsOf(nodes) };
}

/**
 * How far a drag at (x, y) in a view this size scrolls it this frame, added to the view's translation: positive near
 * the left or top edge, negative near the right or bottom. The same curve as React Flow's auto-pan.
 */
export function edgeScroll(x: number, y: number, width: number, height: number): { dx: number; dy: number } {
  const velocity = (value: number, size: number) => {
    const margin = edgeScrollMargin;
    if (value < margin) return Math.min(Math.max(Math.abs(value - margin), 1), margin) / margin;
    if (value > size - margin) return -Math.min(Math.max(Math.abs(value - (size - margin)), 1), margin) / margin;
    return 0;
  };
  return { dx: velocity(x, width) * edgeScrollSpeed, dy: velocity(y, height) * edgeScrollSpeed };
}

/** A view where a canvas point p is drawn at p * zoom + (x, y), as React Flow places it. */
export type Viewport = { x: number; y: number; zoom: number };

/** The frames of these drawn nodes together, or undefined when none is drawn. */
export function nodeBounds(layout: MapLayout, ids: readonly string[]): Bounds | undefined {
  const found = layout.nodes.filter(node => ids.includes(node.id));
  return found.length ? boundsOf(found) : undefined;
}

/**
 * The smallest change to `view` that shows `rect` whole with `revealPadding` around it: a pan when it fits, and a zoom
 * out about its center first when it does not. A rect already in view leaves the view as it is.
 */
export function revealRect(rect: Bounds, view: Viewport, width: number, height: number): Viewport {
  const pad = revealPadding;
  const fitWidth = Math.max(1, width - pad * 2) / Math.max(1, rect.maxX - rect.minX);
  const fitHeight = Math.max(1, height - pad * 2) / Math.max(1, rect.maxY - rect.minY);
  const zoom = Math.max(Math.min(view.zoom, fitWidth, fitHeight), minZoom);
  const centerX = (rect.minX + rect.maxX) / 2;
  const centerY = (rect.minY + rect.maxY) / 2;
  let x = view.x + centerX * (view.zoom - zoom);
  let y = view.y + centerY * (view.zoom - zoom);
  const left = rect.minX * zoom + x, right = rect.maxX * zoom + x;
  if (left < pad) x += pad - left; else if (right > width - pad) x -= right - (width - pad);
  const top = rect.minY * zoom + y, bottom = rect.maxY * zoom + y;
  if (top < pad) y += pad - top; else if (bottom > height - pad) y -= bottom - (height - pad);
  return { x, y, zoom };
}

/** Puts every chosen node back in its automatic slot. Main nodes have no slot and stay where they are. */
export function resetPositions(nodes: readonly MapNode[], ids: Iterable<string>, now: number): MapNode[] {
  const live = nodes.filter(node => !node.trashed);
  const out: MapNode[] = [];
  for (const id of new Set(ids)) {
    const node = live.find(item => item.id === id);
    if (!node || isFloating(live, id) || !hasPosition(node)) continue;
    out.push({ ...positioned(node, 0, 0, false), rev: node.rev + 1, modified: now });
  }
  return out;
}

function lastTopRank(live: readonly MapNode[]): string | null {
  const parents = effectiveParents(live);
  const tops = live.filter(node => (parents.get(node.id) ?? '') === '').sort(byRank);
  return tops[tops.length - 1]?.rank ?? null;
}

/** Turns a node and its subtree into a main node of its own, centered at (x, y). */
export function detachNode(nodes: readonly MapNode[], id: string, x: number, y: number, now: number): MapNode | undefined {
  const live = nodes.filter(node => !node.trashed);
  const node = live.find(item => item.id === id);
  if (!node || id === rootID || isFloating(live, id)) return;
  const rank = rankBetween(lastTopRank(live), null);
  return positioned({ ...node, parent: '', rank, rev: node.rev + 1, modified: now }, Math.round(x), Math.round(y), true);
}

/** A new main node of its own, below everything the map shows. */
export function addMainNode(board: string, nodes: readonly MapNode[], layout: MapLayout, now: number, title = newNodeTitle, id = newID()): MapNode {
  const live = nodes.filter(node => !node.trashed);
  const bottom = Number.isFinite(layout.bounds.maxY) ? layout.bounds.maxY : 0;
  const created = newNode(board, '', rankBetween(lastTopRank(live), null), title, now, id);
  return positioned(created, 0, Math.round(bottom + mainNodeGap + layoutSpec.rootHeight / 2), true);
}

/** The nodes under `focusID`, with its children as main branches, so focus mode lays out only that subtree. */
export function focusNodes(nodes: readonly MapNode[], focusID: string, color = ''): MapNode[] {
  const live = nodes.filter(node => !node.trashed);
  const parents = effectiveParents(live);
  const inside = descendantIDs(live, focusID);
  return live.filter(node => inside.has(node.id)).map(node => {
    const up = parents.get(node.id) ?? '';
    if (up !== focusID) return { ...node, parent: up };
    const top = { ...node, parent: '', color: cleanColor(node.color) || cleanColor(color) };
    return node.floating ? positioned(top, finite(node.dx), finite(node.dy), false) : top;
  });
}

export type NavDirection = 'up' | 'down' | 'left' | 'right';

export function navigateMap(layout: MapLayout, currentID: string, direction: NavDirection): string | undefined {
  const current = layout.nodes.find(item => item.id === currentID);
  if (!current) return layout.nodes[0]?.id;
  if (direction === 'up' || direction === 'down') {
    if (current.depth === 0) {
      const tops = layout.nodes.filter(item => item.depth === 0).sort((a, b) => a.y - b.y || a.x - b.x);
      return tops[tops.findIndex(item => item.id === current.id) + (direction === 'up' ? -1 : 1)]?.id;
    }
    const siblings = layout.nodes
      .filter(item => item.parent === current.parent && item.side === current.side)
      .sort((a, b) => a.y - b.y);
    const index = siblings.findIndex(item => item.id === current.id);
    const next = direction === 'up' ? index - 1 : index + 1;
    return siblings[next]?.id;
  }
  const dir = direction === 'right' ? 1 : -1;
  if (current.depth === 0) {
    const kids = layout.nodes.filter(item => item.parent === current.id && item.side === dir).sort((a, b) => a.y - b.y);
    return kids[0]?.id;
  }
  if (current.side === dir) {
    const kids = layout.nodes.filter(item => item.parent === current.id).sort((a, b) => a.y - b.y);
    return kids[0]?.id;
  }
  return current.parent || rootID;
}

/**
 * The selection after a click: empty when it missed every node, otherwise that node alone. Shift adds the node or takes
 * it out, but never empties the selection.
 */
export function clickSelection(selection: string[], hitID: string | null, extend: boolean): string[] {
  if (!hitID) return [];
  if (!extend) return [hitID];
  if (!selection.includes(hitID)) return [...selection, hitID];
  return selection.length > 1 ? selection.filter(id => id !== hitID) : selection;
}

// MARK: Cross connections

/**
 * One MindMapConnection record: an extra line from one node to another that is not its parent or child. `from` and
 * `to` are node ids or `rootID`. `curveX` and `curveY` move the line's midpoint off the straight path, bending it.
 * `color` is empty for the theme accent, `text` for the theme text color, or `#RRGGBB`.
 */
export type MapConnection = {
  id: string; board: string; from: string; to: string; title: string; curveX: number; curveY: number;
  startMarker: string; endMarker: string; width: number; dashed: boolean; color: string;
  rev: number; trashed: number; modified: number;
};
export type ConnectionField = 'ends' | 'title' | 'curve' | 'style' | 'trashed';
export const connectionFields: readonly ConnectionField[] = ['ends', 'title', 'curve', 'style', 'trashed'];

export const linkMarkers = ['none', 'arrow', 'dot'] as const;
export const minLinkWidth = 1;
export const maxLinkWidth = 6;
export const defaultLinkWidth = 2;
export const textLinkColor = 'text';
/** How close, in layout points, a click must land to a line to pick it. */
export const linkHitTolerance = 6;
export const linkHitSteps = 24;

export function cleanMarker(value: string, fallback: string): string {
  return (linkMarkers as readonly string[]).includes(value) ? value : fallback;
}

export function cleanLinkWidth(value: number): number {
  if (!Number.isFinite(value)) return defaultLinkWidth;
  return Math.min(Math.max(Math.round(value), minLinkWidth), maxLinkWidth);
}

export function cleanLinkColor(value: string): string {
  return value === textLinkColor ? value : cleanColor(value);
}

export function newConnection(board: string, from: string, to: string, now: number, id = newID()): MapConnection {
  return {
    id, board: board.toUpperCase(), from, to, title: '', curveX: 0, curveY: 0, startMarker: 'none', endMarker: 'arrow',
    width: defaultLinkWidth, dashed: true, color: '', rev: 1, trashed: 0, modified: now,
  };
}

/** The drawn parent of a node: its tree parent, the map name for a main branch, or undefined for a main node of its own. */
function treeParent(id: string, live: readonly MapNode[], parents: Map<string, string>): string | undefined {
  if (id === rootID) return;
  const node = live.find(item => item.id === id);
  if (!node) return;
  const up = parents.get(id) ?? '';
  if (up) return up;
  return node.floating ? undefined : rootID;
}

/** A connection joins two different live nodes (or the map name) that are not parent and child, once per pair. */
export function canConnect(from: string, to: string, nodes: readonly MapNode[], connections: readonly MapConnection[]): boolean {
  if (!from || !to || from === to) return false;
  const live = nodes.filter(node => !node.trashed);
  const ids = new Set(live.map(node => node.id));
  if ((from !== rootID && !ids.has(from)) || (to !== rootID && !ids.has(to))) return false;
  const parents = effectiveParents(live);
  if (treeParent(to, live, parents) === from || treeParent(from, live, parents) === to) return false;
  return !connections.some(link => !link.trashed && ((link.from === from && link.to === to) || (link.from === to && link.to === from)));
}

function bumpLink(link: MapConnection, now: number, change: Partial<MapConnection>): MapConnection {
  return { ...link, ...change, rev: link.rev + 1, modified: now };
}

export function trashLink(link: MapConnection, now: number): MapConnection {
  return bumpLink(link, now, { trashed: now });
}

/** The live connections that end at any of these nodes, trashed, for when the nodes are deleted. */
export function trashLinksTouching(ids: ReadonlySet<string>, connections: Iterable<MapConnection>, now: number): MapConnection[] {
  return [...connections].filter(link => !link.trashed && (ids.has(link.from) || ids.has(link.to))).map(link => trashLink(link, now));
}

/** Bends a line so its midpoint sits (x, y) from the straight midpoint, in whole points. Zero straightens it. */
export function curveLink(link: MapConnection, x: number, y: number, now: number): MapConnection | undefined {
  const cx = Number.isFinite(x) ? Math.floor(x + 0.5) + 0 : 0;
  const cy = Number.isFinite(y) ? Math.floor(y + 0.5) + 0 : 0;
  if (cx === link.curveX && cy === link.curveY) return;
  return bumpLink(link, now, { curveX: cx, curveY: cy });
}

/** A new title, or an empty one to take it off. */
export function retitleLink(link: MapConnection, title: string, now: number): MapConnection | undefined {
  const label = clean(title);
  if (label === link.title) return;
  return bumpLink(link, now, { title: label });
}

export type LinkStyle = { startMarker?: string; endMarker?: string; width?: number; dashed?: boolean; color?: string };

export function restyleLink(link: MapConnection, style: LinkStyle, now: number): MapConnection | undefined {
  const next = { ...link };
  if (style.startMarker !== undefined) next.startMarker = cleanMarker(style.startMarker, link.startMarker);
  if (style.endMarker !== undefined) next.endMarker = cleanMarker(style.endMarker, link.endMarker);
  if (style.width !== undefined) next.width = cleanLinkWidth(style.width);
  if (style.dashed !== undefined) next.dashed = style.dashed;
  if (style.color !== undefined) next.color = cleanLinkColor(style.color);
  if (next.startMarker === link.startMarker && next.endMarker === link.endMarker && next.width === link.width
    && next.dashed === link.dashed && next.color === link.color) return;
  return bumpLink(next, now, {});
}

export function changedLinkFields(before: MapConnection | undefined, after: MapConnection): ConnectionField[] {
  if (!before) return [...connectionFields];
  const fields: ConnectionField[] = [];
  if (before.board !== after.board || before.from !== after.from || before.to !== after.to) fields.push('ends');
  if (before.title !== after.title) fields.push('title');
  if (before.curveX !== after.curveX || before.curveY !== after.curveY) fields.push('curve');
  if (before.startMarker !== after.startMarker || before.endMarker !== after.endMarker || before.width !== after.width
    || before.dashed !== after.dashed || before.color !== after.color) fields.push('style');
  if (before.trashed !== after.trashed) fields.push('trashed');
  return fields;
}

/** The server connection with this tab's unsent groups on top. */
export function mergeLink(server: MapConnection, local: MapConnection | undefined, dirty: ReadonlySet<ConnectionField>): MapConnection {
  if (!local || !dirty.size) return server;
  const next = { ...server, rev: Math.max(server.rev, local.rev), modified: Math.max(server.modified, local.modified) };
  if (dirty.has('ends')) { next.board = local.board; next.from = local.from; next.to = local.to; }
  if (dirty.has('title')) next.title = local.title;
  if (dirty.has('curve')) { next.curveX = local.curveX; next.curveY = local.curveY; }
  if (dirty.has('style')) {
    next.startMarker = local.startMarker; next.endMarker = local.endMarker; next.width = local.width;
    next.dashed = local.dashed; next.color = local.color;
  }
  if (dirty.has('trashed')) next.trashed = local.trashed;
  return next;
}

export function expiredLinks(links: Iterable<MapConnection>, now: number): MapConnection[] {
  return [...links].filter(link => link.trashed > 0 && now - link.trashed > trashRetentionMs);
}

/** A connection as drawn: a quadratic curve from the edge of one node to the edge of the other through `mid`. */
export type LinkPath = {
  id: string; startX: number; startY: number; controlX: number; controlY: number; endX: number; endY: number;
  midX: number; midY: number; title: string; color: string; width: number; dashed: boolean; startMarker: string; endMarker: string;
};

type Box = { x: number; y: number; width: number; height: number };

/** Where a line from the node's center toward (x, y) leaves its frame. */
export function edgePoint(node: Box, x: number, y: number): { x: number; y: number } {
  const dx = x - node.x, dy = y - node.y;
  if (dx === 0 && dy === 0) return { x: node.x, y: node.y };
  const tx = dx === 0 ? Infinity : node.width / 2 / Math.abs(dx);
  const ty = dy === 0 ? Infinity : node.height / 2 / Math.abs(dy);
  const t = Math.min(tx, ty);
  return { x: node.x + dx * t, y: node.y + dy * t };
}

/** The curve passes through the straight midpoint moved by the connection's curve, at its own halfway point. */
export function linkPath(link: MapConnection, from: Box, to: Box): LinkPath {
  const midX = (from.x + to.x) / 2 + link.curveX;
  const midY = (from.y + to.y) / 2 + link.curveY;
  const start = edgePoint(from, midX, midY);
  const end = edgePoint(to, midX, midY);
  return {
    id: link.id, startX: start.x, startY: start.y, controlX: 2 * midX - (start.x + end.x) / 2, controlY: 2 * midY - (start.y + end.y) / 2,
    endX: end.x, endY: end.y, midX, midY, title: link.title, color: link.color, width: link.width, dashed: link.dashed,
    startMarker: link.startMarker, endMarker: link.endMarker,
  };
}

/** The live connections whose two ends are both drawn, in id order. */
export function linkPaths(layout: MapLayout, connections: readonly MapConnection[]): LinkPath[] {
  const byID = new Map<string, LayoutNode>();
  for (const node of layout.nodes) if (!byID.has(node.id)) byID.set(node.id, node);
  return connections
    .filter(link => !link.trashed && link.from !== link.to)
    .sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))
    .flatMap(link => {
      const from = byID.get(link.from), to = byID.get(link.to);
      return from && to ? [linkPath(link, from, to)] : [];
    });
}

export function linkPoint(path: LinkPath, t: number): { x: number; y: number } {
  const u = 1 - t;
  return {
    x: u * u * path.startX + 2 * u * t * path.controlX + t * t * path.endX,
    y: u * u * path.startY + 2 * u * t * path.controlY + t * t * path.endY,
  };
}

function segmentDistance(px: number, py: number, a: { x: number; y: number }, b: { x: number; y: number }): number {
  const dx = b.x - a.x, dy = b.y - a.y;
  const length = dx * dx + dy * dy;
  const t = length === 0 ? 0 : Math.min(Math.max(((px - a.x) * dx + (py - a.y) * dy) / length, 0), 1);
  return Math.hypot(a.x + t * dx - px, a.y + t * dy - py);
}

/** The topmost line within `tolerance` of (x, y), or undefined. */
export function linkHit(paths: readonly LinkPath[], x: number, y: number, tolerance = linkHitTolerance): string | undefined {
  for (let index = paths.length - 1; index >= 0; index--) {
    const path = paths[index];
    let last = { x: path.startX, y: path.startY };
    for (let step = 1; step <= linkHitSteps; step++) {
      const next = linkPoint(path, step / linkHitSteps);
      if (segmentDistance(x, y, last, next) <= tolerance) return path.id;
      last = next;
    }
  }
}

type Point = { x: number; y: number };

/** The dash pattern for a dashed line of this width. */
export function linkDash(width: number): [number, number] {
  return [width * 3, width * 2.5];
}

/** An arrowhead's three corners, its tip on the line's end and pointing the way the curve arrives there. */
export function arrowHead(tip: Point, control: Point, other: Point, width: number): [Point, Point, Point] {
  let dx = tip.x - control.x, dy = tip.y - control.y;
  if (dx === 0 && dy === 0) { dx = tip.x - other.x; dy = tip.y - other.y; }
  const length = Math.max(Math.hypot(dx, dy), 0.0001);
  const ux = dx / length, uy = dy / length;
  const size = 7 + width * 2;
  const baseX = tip.x - ux * size, baseY = tip.y - uy * size;
  return [tip, { x: baseX - uy * size * 0.55, y: baseY + ux * size * 0.55 }, { x: baseX + uy * size * 0.55, y: baseY - ux * size * 0.55 }];
}

export function dotRadius(width: number): number {
  return 2.5 + width;
}

/** The radius of the handle at a selected line's midpoint that bends it. */
export const linkHandleRadius = 6;

/** The layout's bounds grown to hold every line's ends and midpoint, so export does not cut a curve off. */
export function boundsWithLinks(layout: MapLayout, paths: readonly LinkPath[]): Bounds {
  const b = { ...layout.bounds };
  for (const path of paths) {
    for (const [x, y] of [[path.startX, path.startY], [path.midX, path.midY], [path.endX, path.endY]]) {
      b.minX = Math.min(b.minX, x); b.minY = Math.min(b.minY, y); b.maxX = Math.max(b.maxX, x); b.maxY = Math.max(b.maxY, y);
    }
  }
  return b;
}

/**
 * One undo step. Deleting nodes trashes the connections that end at them in the same step, so undo brings them back
 * together; a connection edit alone has no node changes. The labels are the map's center before and after, when the step
 * changed it.
 */
export type UndoEntry = {
  before: MapNode[];
  after: MapNode[];
  selectBefore: string;
  selectAfter: string;
  linksBefore?: MapConnection[];
  linksAfter?: MapConnection[];
  labelBefore?: string;
  labelAfter?: string;
};

export class MindMapHistory {
  private undoStack: UndoEntry[] = [];
  private redoStack: UndoEntry[] = [];
  private limit: number;

  constructor(limit = 100) {
    this.limit = limit;
  }

  get canUndo(): boolean { return this.undoStack.length > 0; }
  get canRedo(): boolean { return this.redoStack.length > 0; }

  push(entry: UndoEntry) {
    this.undoStack.push(entry);
    if (this.undoStack.length > this.limit) this.undoStack.shift();
    this.redoStack = [];
  }

  popUndo(): UndoEntry | undefined {
    const entry = this.undoStack.pop();
    if (entry) this.redoStack.push(entry);
    return entry;
  }

  popRedo(): UndoEntry | undefined {
    const entry = this.redoStack.pop();
    if (entry) this.undoStack.push(entry);
    return entry;
  }

  clear() {
    this.undoStack = [];
    this.redoStack = [];
  }
}
