import { byRank, clean, ranks } from '../kanban/model.ts';
import starter from '../../../shared/mindmap-starter.json' with { type: 'json' };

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

export type MapDoc = { name: string; version: number };

/** One MindMapNode record. `parent` is empty for a main branch. `trashed` is 0 or the removal time in ms. */
export type MapNode = {
  id: string; board: string; parent: string; rank: string; title: string;
  collapsed: boolean; color: string; rev: number; trashed: number; modified: number;
};
export type NodeField = 'placement' | 'title' | 'collapsed' | 'color' | 'trashed';
export const nodeFields: readonly NodeField[] = ['placement', 'title', 'collapsed', 'color', 'trashed'];

export const layoutSpec = {
  nodeHeight: 34, rootHeight: 48, charWidth: 8, rootCharWidth: 10, paddingX: 28,
  minWidth: 72, maxWidth: 240, rootMaxWidth: 280, levelGap: 56, siblingGap: 14,
} as const;

/** Main-branch colors, in branch order. A node's own `color` overrides it for that node and its subtree. */
export const palette = ['#E8590C', '#1C7ED6', '#2F9E44', '#AE3EC9', '#F08C00', '#0C8599', '#D6336C', '#5C7CFA'] as const;

// MARK: Board note

function uuidBytes(id: string): Uint8Array {
  const hex = id.replace(/-/g, '');
  const bytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return bytes;
}

async function nameID(name: string): Promise<string> {
  const encoded = new TextEncoder().encode(name);
  const payload = new Uint8Array(16 + encoded.length);
  payload.set(uuidBytes(mapNamespace));
  payload.set(encoded, 16);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', payload));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = [...digest.slice(0, 16)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}

/** The same CloudKit note id on every client for one map folder. */
export function mapNoteID(folder: string): Promise<string> {
  return nameID(`mindmap\0${folder.trim().toLowerCase()}`);
}

/** A starter node's id, fixed per map, so two clients seeding the same map write the same records. */
export function starterNodeID(board: string, key: string): Promise<string> {
  return nameID(`mindmap-node\0${board.toUpperCase()}\0${key}`);
}

export function freshDoc(name: string): MapDoc {
  return { name: clean(name) || defaultMapName, version: 1 };
}

function heading(body: string): string {
  const line = body.split(/\r?\n/).find(item => /^#\s+\S/.test(item));
  return clean(line?.replace(/^#\s+/, '') ?? '') || defaultMapName;
}

export function parseMap(body: string): MapDoc | undefined {
  const start = body.indexOf(boardMarker);
  if (start < 0) return;
  const end = body.indexOf(markerEnd, start + boardMarker.length);
  if (end < 0) return;
  let raw: unknown;
  try { raw = JSON.parse(body.slice(start + boardMarker.length, end)); } catch { return; }
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return;
  const v = (raw as { v?: unknown }).v;
  return { name: heading(body), version: typeof v === 'number' && Number.isFinite(v) && v >= 1 ? Math.floor(v) : 1 };
}

/** The one canonical text for a map note, the same bytes on every client. */
export function mapBody(doc: MapDoc): string {
  return `# ${clean(doc.name) || defaultMapName}\n\n${boardMarker}{"v":${Math.max(1, doc.version)}}${markerEnd}\n`;
}

export function renameMap(body: string, name: string): string | undefined {
  const doc = parseMap(body);
  const label = clean(name);
  if (!doc || !label || label === doc.name) return;
  return mapBody({ ...doc, name: label });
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

export function isMindMapFolder(folder: string | undefined, notes: readonly FolderNote[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  if (top === trashFolder) return false;
  return notes.some(note => !inTrash(note) && (note.folder === top || note.folder.startsWith(`${top}/`)) && isMapNote(note));
}

/** The map note a folder shows: the one with the folder's map id, otherwise the lowest id. */
export function mapNoteIn<T extends FolderNote & { id: string; kind?: string }>(notes: readonly T[], folder: string, preferred?: string): T | undefined {
  const top = folder.split('/')[0];
  if (!top) return;
  const maps = notes.filter(note => !inTrash(note) && (note.folder === top || note.folder.startsWith(`${top}/`)) && (isMapNote(note) || (!!note.partial && note.kind === 'mindmap')));
  const match = preferred ? maps.find(note => note.id.toUpperCase() === preferred.toUpperCase()) : undefined;
  if (match) return match;
  return [...maps].sort((a, b) => (a.id.toUpperCase() < b.id.toUpperCase() ? -1 : 1))[0];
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
  return { id, board: board.toUpperCase(), parent, rank, title: clean(title) || newNodeTitle, collapsed: false, color: '', rev: 1, trashed: 0, modified: now };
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

export function changedFields(before: MapNode | undefined, after: MapNode): NodeField[] {
  if (!before) return [...nodeFields];
  const fields: NodeField[] = [];
  if (before.board !== after.board || before.parent !== after.parent || before.rank !== after.rank) fields.push('placement');
  if (before.title !== after.title) fields.push('title');
  if (before.collapsed !== after.collapsed) fields.push('collapsed');
  if (before.color !== after.color) fields.push('color');
  if (before.trashed !== after.trashed) fields.push('trashed');
  return fields;
}

/** The server node with this device's unsent groups on top, so a fold here and a rename elsewhere both survive. */
export function mergeNode(server: MapNode, local: MapNode | undefined, dirty: ReadonlySet<NodeField>): MapNode {
  if (!local || !dirty.size) return server;
  const next = { ...server, rev: Math.max(server.rev, local.rev), modified: Math.max(server.modified, local.modified) };
  if (dirty.has('placement')) { next.board = local.board; next.parent = local.parent; next.rank = local.rank; }
  if (dirty.has('title')) next.title = local.title;
  if (dirty.has('collapsed')) next.collapsed = local.collapsed;
  if (dirty.has('color')) next.color = local.color;
  if (dirty.has('trashed')) next.trashed = local.trashed;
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

function codePoints(value: string): number {
  let count = 0;
  for (const _ of value) count++;
  return count;
}

export function nodeWidth(title: string, root = false): number {
  const s = layoutSpec;
  const width = codePoints(title) * (root ? s.rootCharWidth : s.charWidth) + s.paddingX;
  return Math.min(Math.max(width, s.minWidth), root ? s.rootMaxWidth : s.maxWidth);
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
    const size = Math.max(s.nodeHeight, block);
    extent.set(node.id, size);
    return size;
  };
  const mains = childrenOf('');
  for (const node of mains) measure(node);
  const label = clean(title) || defaultMapName;
  const rootWidth = nodeWidth(label, true);
  const out: LayoutNode[] = [{ id: rootID, title: label, parent: '', x: 0, y: 0, width: rootWidth, height: s.rootHeight, depth: 0, side: 0, branch: -1, color: '', collapsed: false, hidden: 0, children: mains.length }];
  const edges: LayoutEdge[] = [];
  const colorOf = (node: MapNode, inherited: string) => cleanColor(node.color) || inherited;
  const place = (node: MapNode, parentID: string, parentX: number, parentWidth: number, y: number, side: 1 | -1, depth: number, branch: number, inherited: string) => {
    const width = nodeWidth(node.title);
    const x = parentX + side * (parentWidth / 2 + s.levelGap + width / 2);
    const color = colorOf(node, inherited);
    const all = childrenOf(node.id);
    const folded = !open(node);
    out.push({ id: node.id, title: node.title, parent: parentID, x, y, width, height: s.nodeHeight, depth, side, branch, color, collapsed: folded, hidden: folded ? descendants(node.id) : 0, children: all.length });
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
  const rightCount = Math.ceil(mains.length / 2);
  const sides: [MapNode[], 1 | -1, number][] = [[mains.slice(0, rightCount), 1, 0], [mains.slice(rightCount), -1, rightCount]];
  for (const [list, side, offset] of sides) {
    const total = list.reduce((sum, node) => sum + extent.get(node.id)!, 0) + s.siblingGap * Math.max(0, list.length - 1);
    let cursor = -total / 2;
    list.forEach((node, index) => {
      const size = extent.get(node.id)!;
      const branch = offset + index;
      place(node, rootID, 0, rootWidth, cursor + size / 2, side, 1, branch, palette[branch % palette.length]);
      cursor += size + s.siblingGap;
    });
  }
  const bounds = out.reduce<Bounds>((box, node) => ({
    minX: Math.min(box.minX, node.x - node.width / 2), minY: Math.min(box.minY, node.y - node.height / 2),
    maxX: Math.max(box.maxX, node.x + node.width / 2), maxY: Math.max(box.maxY, node.y + node.height / 2),
  }), { minX: Infinity, minY: Infinity, maxX: -Infinity, maxY: -Infinity });
  return { nodes: out, edges, bounds };
}
