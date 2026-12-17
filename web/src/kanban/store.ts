import type { CloudCard } from '../cloudSchema.ts';
import {
  boardBody, changedFields, expiredCards, importLegacy, mergeCard, restoreCard, settleUnranked, trashCard, validRank,
  type BoardDoc, type Card, type CardField,
} from './model.ts';

export type CardSave = { card: CloudCard } | { failed: string };
export type CardWriter = {
  save(writes: { card: Card; groups: readonly CardField[]; tag?: string }[]): Promise<Map<string, CardSave>>;
  remove(ids: readonly string[]): Promise<string[]>;
};
export type BoardNote = { id: string; body: string; doc: BoardDoc };

type Pending = { groups: Set<CardField>; generation: number };

const retryMs = 5_000;
const schemaRetryMs = 15 * 60_000;
const confirmMs = 30_000;
const batchSize = 50;
const schemaCodes = new Set(['BAD_REQUEST', 'INVALID_ARGUMENTS']);

/**
 * Cards for every board on this tab. Local edits show at once and save in the background, one record per card.
 * Remote cards replace local ones unless a field is still waiting to save; those fields stay as this tab set them.
 */
export class KanbanStore {
  private remote = new Map<string, CloudCard>();
  private local = new Map<string, Card>();
  private pending = new Map<string, Pending>();
  private confirmed = new Map<string, { card: CloudCard; at: number }>();
  private saving = new Set<string>();
  private held: ReadonlyMap<string, CloudCard> | null = null;
  private holding = false;
  private writer?: CardWriter;
  private blockedUntil = 0;
  private timer: ReturnType<typeof setTimeout> | undefined;
  private importing = new Set<string>();
  private removing = new Set<string>();
  private listeners = new Set<() => void>();
  private view: ReadonlyMap<string, Card> = new Map();
  private problem = '';

  private now: () => number;

  constructor(now: () => number = Date.now) {
    this.now = now;
  }

  subscribe = (listener: () => void) => {
    this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  };

  getSnapshot = (): ReadonlyMap<string, Card> => this.view;

  /** A short message while cards cannot reach iCloud, or an empty string. */
  status(): string { return this.problem; }

  connect(writer: CardWriter | undefined) {
    this.writer = writer;
    this.schedule(0);
  }

  reset() {
    this.remote.clear(); this.local.clear(); this.pending.clear(); this.confirmed.clear(); this.saving.clear();
    this.importing.clear(); this.removing.clear(); this.held = null; this.holding = false; this.blockedUntil = 0; this.problem = '';
    if (this.timer) clearTimeout(this.timer);
    this.timer = undefined;
    this.publish();
  }

  /** The card records from the latest iCloud read. While a card is being dragged they wait until it drops. */
  receive(cards: ReadonlyMap<string, CloudCard>) {
    if (this.holding) { this.held = cards; return; }
    this.apply(cards);
  }

  /** Holds remote changes during a drag so the lanes under the pointer do not move. */
  hold(on: boolean) {
    this.holding = on;
    if (on || !this.held) return;
    const cards = this.held;
    this.held = null;
    this.apply(cards);
  }

  card(id: string): Card | undefined { return this.view.get(id); }

  cards(board: string): Card[] {
    const key = board.toUpperCase();
    return [...this.view.values()].filter(card => card.board.toUpperCase() === key);
  }

  /** Records a local change. Only the changed groups are sent. */
  change(next: Card) {
    const before = this.view.get(next.id);
    const groups = changedFields(before, next);
    if (!groups.length) return;
    const pending = this.pending.get(next.id) ?? { groups: new Set<CardField>(), generation: 0 };
    for (const group of groups) pending.groups.add(group);
    pending.generation++;
    this.pending.set(next.id, pending);
    this.local.set(next.id, next);
    this.publish();
    this.schedule(0);
  }

  /** Moves a card to the trash and returns the card as it was, for Undo. */
  trash(id: string): Card | undefined {
    const card = this.view.get(id);
    if (!card || card.trashed) return;
    this.change(trashCard(card, this.now()));
    return card;
  }

  restore(id: string) {
    const card = this.view.get(id);
    if (card?.trashed) this.change(restoreCard(card, this.now()));
  }

  /** Removes every live card in a lane, for a lane that is removed. */
  trashLane(board: string, lane: string) {
    for (const card of this.cards(board)) if (card.lane === lane && !card.trashed) this.change(trashCard(card, this.now()));
  }

  /**
   * After a full iCloud read: turns cards embedded by older clients into records, settles records without a rank,
   * deletes cards trashed more than thirty days ago, and deletes cards whose board note is gone for good.
   */
  reconcile(boards: readonly BoardNote[], knownNotes: ReadonlySet<string>, saveBoard: (board: BoardNote, body: string) => Promise<unknown>) {
    const now = this.now();
    for (const board of boards) {
      const key = board.id.toUpperCase();
      const known = new Map(this.cards(key).map(card => [card.id, card]));
      if ((board.doc.version === 1 || board.doc.cards.length) && !this.importing.has(key)) {
        const result = importLegacy(board.doc, key, known, now);
        if (result) {
          for (const card of result.cards) this.change(card);
          this.importing.add(key);
          void Promise.resolve(saveBoard(board, boardBody(result.doc))).finally(() => this.importing.delete(key));
        }
      }
      const cards = this.cards(key);
      for (const card of cards) {
        if (validRank(card.rank)) continue;
        const settled = settleUnranked(board.doc, card, cards, now);
        if (settled) this.change(settled);
      }
    }
    const notes = new Set([...knownNotes].map(id => id.toUpperCase()));
    const gone = [...this.remote.values()].filter(card => card.board && !notes.has(card.board.toUpperCase()));
    const purge = [...new Set([...expiredCards(this.remote.values(), now), ...(notes.size ? gone : [])].map(card => card.id))]
      .filter(id => !this.pending.has(id) && !this.removing.has(id));
    if (purge.length && this.writer) {
      for (const id of purge) this.removing.add(id);
      void this.writer.remove(purge).then(ids => {
        for (const id of ids) { this.remote.delete(id); this.confirmed.delete(id); }
        this.publish();
      }).finally(() => { for (const id of purge) this.removing.delete(id); });
    }
  }

  private apply(cards: ReadonlyMap<string, CloudCard>) {
    const now = this.now();
    const next = new Map(cards);
    for (const [id, saved] of this.confirmed) {
      const incoming = next.get(id);
      if (now - saved.at > confirmMs || (incoming?.tag && incoming.tag === saved.card.tag)) { this.confirmed.delete(id); continue; }
      if (!incoming || incoming.modified <= saved.card.modified) next.set(id, saved.card);
    }
    this.remote = next;
    for (const [id, local] of this.local) {
      const pending = this.pending.get(id);
      const server = this.remote.get(id);
      if (!pending) { this.local.delete(id); continue; }
      if (server) this.local.set(id, mergeCard(server, local, pending.groups));
    }
    this.publish();
  }

  private publish() {
    const view = new Map<string, Card>(this.remote);
    for (const [id, card] of this.local) view.set(id, card);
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
      .map(([id, pending]) => ({ card: this.local.get(id)!, groups: [...pending.groups], tag: this.remote.get(id)?.tag, generation: pending.generation }));
    if (!writes.length) return;
    for (const write of writes) this.saving.add(write.card.id);
    let results: Map<string, CardSave>;
    try {
      results = await this.writer.save(writes.map(({ card, groups, tag }) => ({ card, groups, tag })));
    } catch {
      results = new Map(writes.map(write => [write.card.id, { failed: 'UNKNOWN' }]));
    }
    let failure = '';
    for (const write of writes) {
      const id = write.card.id;
      this.saving.delete(id);
      const result = results.get(id) ?? { failed: 'UNKNOWN' };
      if ('failed' in result) { failure = result.failed; continue; }
      this.remote.set(id, result.card);
      this.confirmed.set(id, { card: result.card, at: this.now() });
      const pending = this.pending.get(id);
      if (pending?.generation === write.generation) {
        this.pending.delete(id);
        this.local.delete(id);
      }
    }
    if (failure) {
      this.blockedUntil = this.now() + (schemaCodes.has(failure) ? schemaRetryMs : retryMs);
      this.problem = schemaCodes.has(failure)
        ? 'Kanban cards stay on this tab until the KanbanCard fields are deployed to the CloudKit Production schema.'
        : 'Kanban cards could not reach iCloud. Retrying.';
    } else {
      this.problem = '';
    }
    this.publish();
    if (this.pending.size) this.schedule(failure ? Math.max(0, this.blockedUntil - this.now()) : 0);
  }
}
