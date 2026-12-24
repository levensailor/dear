import {
  changedFields, changedLinkFields, expiredLinks, expiredNodes, mergeLink, mergeNode, restoreNode, toggleCollapsed, trashNode,
  type ConnectionField, type MapConnection, type MapNode, type NodeField,
} from './model.ts';

type Saved<T> = T & { tag?: string };
export type RecordSave<T> = { node: Saved<T> } | { failed: string };
export type RecordWriter<T, F> = {
  save(writes: { node: T; groups: readonly F[]; tag?: string }[]): Promise<Map<string, RecordSave<T>>>;
  remove(ids: readonly string[]): Promise<string[]>;
};
export type NodeSave = RecordSave<MapNode>;
export type NodeWriter = RecordWriter<MapNode, NodeField>;
export type ConnectionWriter = RecordWriter<MapConnection, ConnectionField>;

type Pending<F> = { groups: Set<F>; generation: number };
type MapRecord = { id: string; board: string; rev: number; modified: number; trashed: number };
type Rules<T, F> = {
  changed(before: T | undefined, after: T): F[];
  merge(server: T, local: T | undefined, dirty: ReadonlySet<F>): T;
  expired(records: Iterable<T>, now: number): T[];
  schemaProblem: string;
};

const retryMs = 5_000;
const schemaRetryMs = 15 * 60_000;
const confirmMs = 30_000;
const batchSize = 50;
const schemaCodes = new Set(['BAD_REQUEST', 'INVALID_ARGUMENTS']);

/**
 * One kind of mind map record for every map on this tab. Local edits show at once and save in the background, one
 * record at a time. Remote records replace local ones unless a field is still waiting to save; those fields stay as
 * this tab set them.
 */
class MapRecordStore<T extends MapRecord, F> {
  private remote = new Map<string, Saved<T>>();
  private local = new Map<string, T>();
  private pending = new Map<string, Pending<F>>();
  private confirmed = new Map<string, { node: Saved<T>; at: number }>();
  private saving = new Set<string>();
  private writer?: RecordWriter<T, F>;
  private blockedUntil = 0;
  private timer: ReturnType<typeof setTimeout> | undefined;
  private removing = new Set<string>();
  private listeners = new Set<() => void>();
  protected view: ReadonlyMap<string, T> = new Map();
  private problem = '';
  protected now: () => number;
  private rules: Rules<T, F>;

  constructor(rules: Rules<T, F>, now: () => number = Date.now) {
    this.rules = rules;
    this.now = now;
  }

  subscribe = (listener: () => void) => {
    this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  };

  getSnapshot = (): ReadonlyMap<string, T> => this.view;

  /** A short message while these records cannot reach iCloud, or an empty string. */
  status(): string { return this.problem; }

  connect(writer: RecordWriter<T, F> | undefined) {
    this.writer = writer;
    this.schedule(0);
  }

  reset() {
    this.remote.clear(); this.local.clear(); this.pending.clear(); this.confirmed.clear(); this.saving.clear();
    this.removing.clear(); this.blockedUntil = 0; this.problem = '';
    if (this.timer) clearTimeout(this.timer);
    this.timer = undefined;
    this.publish();
  }

  /** The records from the latest iCloud read. */
  receive(records: ReadonlyMap<string, Saved<T>>) {
    const now = this.now();
    const next = new Map(records);
    for (const [id, saved] of this.confirmed) {
      const incoming = next.get(id);
      if (now - saved.at > confirmMs || (incoming?.tag && incoming.tag === saved.node.tag)) { this.confirmed.delete(id); continue; }
      if (!incoming || incoming.modified <= saved.node.modified) next.set(id, saved.node);
    }
    this.remote = next;
    for (const [id, local] of this.local) {
      const pending = this.pending.get(id);
      const server = this.remote.get(id);
      if (!pending) { this.local.delete(id); continue; }
      if (server) this.local.set(id, this.rules.merge(server, local, pending.groups));
    }
    this.publish();
  }

  node(id: string): T | undefined { return this.view.get(id); }

  nodes(board: string): T[] {
    const key = board.toUpperCase();
    return [...this.view.values()].filter(node => node.board.toUpperCase() === key);
  }

  /** Records a local change. Only the changed groups are sent. */
  change(next: T) {
    if (!this.stage(next)) return;
    this.publish();
    this.schedule(0);
  }

  /** Records several local changes at once (e.g. subtree delete or undo/redo). */
  changeAll(list: readonly T[]) {
    let any = false;
    for (const next of list) if (this.stage(next)) any = true;
    if (!any) return;
    this.publish();
    this.schedule(0);
  }

  /** Restores snapshots for undo/redo, advancing rev and modified so CloudKit accepts them. */
  applySnapshots(snapshots: readonly T[]) {
    const now = this.now();
    this.changeAll(snapshots.map(snap => {
      const current = this.view.get(snap.id);
      const rev = Math.max(snap.rev, current?.rev ?? 0) + 1;
      return { ...snap, rev, modified: now };
    }));
  }

  private stage(next: T): boolean {
    const groups = this.rules.changed(this.view.get(next.id), next);
    if (!groups.length) return false;
    const pending = this.pending.get(next.id) ?? { groups: new Set<F>(), generation: 0 };
    for (const group of groups) pending.groups.add(group);
    pending.generation++;
    this.pending.set(next.id, pending);
    this.local.set(next.id, next);
    return true;
  }

  /** After a full iCloud read: deletes records trashed more than thirty days ago and records whose map note is gone for good. */
  reconcile(knownNotes: ReadonlySet<string>) {
    const now = this.now();
    const notes = new Set([...knownNotes].map(id => id.toUpperCase()));
    const gone = [...this.remote.values()].filter(node => node.board && !notes.has(node.board.toUpperCase()));
    const purge = [...new Set([...this.rules.expired(this.remote.values(), now), ...(notes.size ? gone : [])].map(node => node.id))]
      .filter(id => !this.pending.has(id) && !this.removing.has(id));
    if (!purge.length || !this.writer) return;
    for (const id of purge) this.removing.add(id);
    void this.writer.remove(purge).then(ids => {
      for (const id of ids) { this.remote.delete(id); this.confirmed.delete(id); }
      this.publish();
    }).finally(() => { for (const id of purge) this.removing.delete(id); });
  }

  private publish() {
    const view = new Map<string, T>(this.remote);
    for (const [id, node] of this.local) view.set(id, node);
    this.view = view;
    for (const listener of this.listeners) listener();
  }

  private schedule(delay: number) {
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => { this.timer = undefined; void this.flush(); }, delay);
  }

  private async flush() {
    if (!this.writer || !this.pending.size) return;
    const wait = this.blockedUntil - this.now();
    if (wait > 0) { this.schedule(wait); return; }
    const writes = [...this.pending.entries()]
      .filter(([id]) => !this.saving.has(id) && this.local.has(id))
      .slice(0, batchSize)
      .map(([id, pending]) => ({ node: this.local.get(id)!, groups: [...pending.groups], tag: this.remote.get(id)?.tag, generation: pending.generation }));
    if (!writes.length) return;
    for (const write of writes) this.saving.add(write.node.id);
    let results: Map<string, RecordSave<T>>;
    try {
      results = await this.writer.save(writes.map(({ node, groups, tag }) => ({ node, groups, tag })));
    } catch {
      results = new Map(writes.map(write => [write.node.id, { failed: 'UNKNOWN' }]));
    }
    let failure = '';
    for (const write of writes) {
      const id = write.node.id;
      this.saving.delete(id);
      const result = results.get(id) ?? { failed: 'UNKNOWN' };
      if ('failed' in result) { failure = result.failed; continue; }
      this.remote.set(id, result.node);
      this.confirmed.set(id, { node: result.node, at: this.now() });
      const pending = this.pending.get(id);
      if (pending?.generation === write.generation) {
        this.pending.delete(id);
        this.local.delete(id);
      }
    }
    if (failure) {
      this.blockedUntil = this.now() + (schemaCodes.has(failure) ? schemaRetryMs : retryMs);
      this.problem = schemaCodes.has(failure) ? this.rules.schemaProblem : 'Mind map changes could not reach iCloud. Retrying.';
    } else {
      this.problem = '';
    }
    this.publish();
    if (this.pending.size) this.schedule(failure ? Math.max(0, this.blockedUntil - this.now()) : 0);
  }
}

/** Nodes for every mind map on this tab, one MindMapNode record per node. */
export class MindMapStore extends MapRecordStore<MapNode, NodeField> {
  constructor(now: () => number = Date.now) {
    super({
      changed: changedFields, merge: mergeNode, expired: expiredNodes,
      schemaProblem: 'Mind map changes stay on this tab until the MindMapNode record type is deployed to the CloudKit Production schema.',
    }, now);
  }


  toggle(id: string) {
    const node = this.view.get(id);
    if (node) this.change(toggleCollapsed(node, this.now()));
  }

  trash(id: string): MapNode | undefined {
    const node = this.view.get(id);
    if (!node || node.trashed) return;
    this.change(trashNode(node, this.now()));
    return node;
  }

  restore(id: string) {
    const node = this.view.get(id);
    if (node?.trashed) this.change(restoreNode(node, this.now()));
  }
}

/** Cross connections for every mind map on this tab, one MindMapConnection record per line. */
export class MindMapLinkStore extends MapRecordStore<MapConnection, ConnectionField> {
  constructor(now: () => number = Date.now) {
    super({
      changed: changedLinkFields, merge: mergeLink, expired: expiredLinks,
      schemaProblem: 'Mind map connections stay on this tab until the MindMapConnection record type is deployed to the CloudKit Production schema.',
    }, now);
  }

}
