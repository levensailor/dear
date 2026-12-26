/** Pairwise ranking for Top 10. `shared/topten-pairwise-fixtures.json` pins insert, merge, skip, undo, "too close to call", and stopping early. Swift matches this file. */

export type PairSide = 'left' | 'right';
export type PairwiseMode = 'insert' | 'rerank';
export type PairwiseAction =
  | { type: 'choose'; side: PairSide }
  | { type: 'skip' }
  | { type: 'undo' }
  | { type: 'tooClose' }
  | { type: 'stop' };

export type PairwiseView = {
  mode: PairwiseMode;
  ranked: string[];
  left: string | null;
  right: string | null;
  comparison: number;
  maxComparisons: number;
  done: boolean;
  stopped: boolean;
  skippedItem: boolean;
};

type InsertState = {
  kind: 'insert';
  original: string[];
  item: string;
  ranked: string[];
  lo: number;
  hi: number;
  comparison: number;
  maxComparisons: number;
  done: boolean;
  stopped: boolean;
  skippedItem: boolean;
};

type MergeState = {
  left: string[];
  right: string[];
  li: number;
  ri: number;
  out: string[];
};

type SortOp = { op: 'sort'; items: string[] } | { op: 'merge' };

type RerankState = {
  kind: 'rerank';
  original: string[];
  ranked: string[];
  ops: SortOp[];
  results: string[][];
  merge: MergeState | null;
  comparison: number;
  maxComparisons: number;
  done: boolean;
  stopped: boolean;
  skippedItem: boolean;
};

type EngineState = InsertState | RerankState;

function cleanItem(value: string): string {
  return value.replace(/[\r\n]+/g, ' ').trim();
}

function filled(items: readonly string[]): string[] {
  return items.map(cleanItem).filter(Boolean);
}

/** Worst-case binary-insertion comparisons to place one item among `n` already ranked items. */
export function insertMaxComparisons(n: number): number {
  if (n <= 0) return 0;
  return Math.ceil(Math.log2(n + 1));
}

/** Worst-case merge-sort comparisons: split at floor(n/2), merge up to n-1. 10 items need at most 25. */
export function rerankMaxComparisons(n: number): number {
  if (n <= 1) return 0;
  const mid = Math.floor(n / 2);
  return rerankMaxComparisons(mid) + rerankMaxComparisons(n - mid) + (n - 1);
}

function cloneInsert(state: InsertState): InsertState {
  return { ...state, original: [...state.original], ranked: [...state.ranked] };
}

function cloneMerge(merge: MergeState | null): MergeState | null {
  if (!merge) return null;
  return { left: [...merge.left], right: [...merge.right], li: merge.li, ri: merge.ri, out: [...merge.out] };
}

function cloneRerank(state: RerankState): RerankState {
  return {
    ...state,
    original: [...state.original],
    ranked: [...state.ranked],
    ops: state.ops.map(op => op.op === 'sort' ? { op: 'sort', items: [...op.items] } : { op: 'merge' }),
    results: state.results.map(row => [...row]),
    merge: cloneMerge(state.merge),
  };
}

function cloneState(state: EngineState): EngineState {
  return state.kind === 'insert' ? cloneInsert(state) : cloneRerank(state);
}

function insertMid(state: InsertState): number {
  return Math.floor((state.lo + state.hi) / 2);
}

function insertPair(state: InsertState): { left: string; right: string } | null {
  if (state.done || state.lo >= state.hi) return null;
  return { left: state.item, right: state.ranked[insertMid(state)] };
}

function finishInsert(state: InsertState, at: number) {
  const next = [...state.ranked];
  next.splice(Math.max(0, Math.min(at, next.length)), 0, state.item);
  state.ranked = next;
  state.done = true;
}

function pumpInsert(state: InsertState) {
  if (state.done) return;
  if (state.lo >= state.hi) finishInsert(state, state.lo);
}

function rerankPair(state: RerankState): { left: string; right: string } | null {
  const merge = state.merge;
  if (!merge || state.done) return null;
  if (merge.li >= merge.left.length || merge.ri >= merge.right.length) return null;
  return { left: merge.left[merge.li], right: merge.right[merge.ri] };
}

function finishMerge(state: RerankState) {
  const merge = state.merge;
  if (!merge) return;
  while (merge.li < merge.left.length) merge.out.push(merge.left[merge.li++]);
  while (merge.ri < merge.right.length) merge.out.push(merge.right[merge.ri++]);
  state.results.push(merge.out);
  state.merge = null;
}

function flattenStopped(state: RerankState): string[] {
  const parts: string[] = [];
  // Completed runs were pushed left half first, so reading them in push order
  // keeps the list's earlier items in front.
  for (const row of state.results) parts.push(...row);
  if (state.merge) {
    const merge = state.merge;
    parts.push(...merge.out, ...merge.left.slice(merge.li), ...merge.right.slice(merge.ri));
  }
  // Remaining ops are a stack: later work sits on top. Read from the top so
  // unfinished halves stay in their original left-to-right order.
  for (let i = state.ops.length - 1; i >= 0; i--) {
    const op = state.ops[i];
    if (op.op === 'sort') parts.push(...op.items);
  }
  return parts;
}

function pumpRerank(state: RerankState) {
  while (!state.done) {
    if (state.merge) {
      const merge = state.merge;
      if (merge.li < merge.left.length && merge.ri < merge.right.length) return;
      finishMerge(state);
      continue;
    }
    if (state.ops.length === 0) {
      state.ranked = state.results[0] ? [...state.results[0]] : [...state.original];
      state.done = true;
      return;
    }
    const op = state.ops.pop()!;
    if (op.op === 'sort') {
      if (op.items.length <= 1) {
        state.results.push([...op.items]);
      } else {
        const mid = Math.floor(op.items.length / 2);
        state.ops.push({ op: 'merge' });
        state.ops.push({ op: 'sort', items: op.items.slice(mid) });
        state.ops.push({ op: 'sort', items: op.items.slice(0, mid) });
      }
      continue;
    }
    const right = state.results.pop() ?? [];
    const left = state.results.pop() ?? [];
    state.merge = { left, right, li: 0, ri: 0, out: [] };
  }
}

function startInsert(ranked: readonly string[], item: string): InsertState {
  const original = filled(ranked);
  const next = cleanItem(item);
  const state: InsertState = {
    kind: 'insert',
    original,
    item: next,
    ranked: [...original],
    lo: 0,
    hi: original.length,
    comparison: 0,
    maxComparisons: insertMaxComparisons(original.length),
    done: !next,
    stopped: false,
    skippedItem: false,
  };
  if (!next) {
    state.ranked = [...original];
    return state;
  }
  if (original.length === 0) {
    state.ranked = [next];
    state.done = true;
    return state;
  }
  return state;
}

function startRerank(items: readonly string[]): RerankState {
  const original = filled(items);
  const state: RerankState = {
    kind: 'rerank',
    original,
    ranked: [...original],
    ops: original.length > 1 ? [{ op: 'sort', items: [...original] }] : [],
    results: original.length > 1 ? [] : original.length === 1 ? [[original[0]]] : [],
    merge: null,
    comparison: 0,
    maxComparisons: rerankMaxComparisons(original.length),
    done: original.length <= 1,
    stopped: false,
    skippedItem: false,
  };
  pumpRerank(state);
  return state;
}

function viewOf(state: EngineState): PairwiseView {
  const pair = state.kind === 'insert' ? insertPair(state) : rerankPair(state);
  const showing = !!pair && !state.done;
  return {
    mode: state.kind,
    ranked: [...state.ranked],
    left: showing ? pair!.left : null,
    right: showing ? pair!.right : null,
    comparison: showing ? state.comparison + 1 : state.comparison,
    maxComparisons: state.maxComparisons,
    done: state.done,
    stopped: state.stopped,
    skippedItem: state.skippedItem,
  };
}

function applyChoose(state: EngineState, side: PairSide) {
  if (state.done) return;
  if (state.kind === 'insert') {
    if (state.lo >= state.hi) {
      pumpInsert(state);
      return;
    }
    const mid = insertMid(state);
    if (side === 'left') state.hi = mid;
    else state.lo = mid + 1;
    state.comparison += 1;
    pumpInsert(state);
    return;
  }
  const merge = state.merge;
  if (!merge) return;
  if (side === 'left') merge.out.push(merge.left[merge.li++]);
  else merge.out.push(merge.right[merge.ri++]);
  state.comparison += 1;
  pumpRerank(state);
}

/** One pairwise session. Insert places a new item with binary search; rerank is a merge-sort of the current list. */
export class PairwiseSession {
  private state: EngineState;
  private history: EngineState[] = [];

  private constructor(state: EngineState) {
    this.state = state;
  }

  static insert(ranked: readonly string[], item: string): PairwiseSession {
    return new PairwiseSession(startInsert(ranked, item));
  }

  static rerank(items: readonly string[]): PairwiseSession {
    return new PairwiseSession(startRerank(items));
  }

  view(): PairwiseView {
    return viewOf(this.state);
  }

  choose(side: PairSide) {
    if (this.state.done) return;
    this.history.push(cloneState(this.state));
    applyChoose(this.state, side);
  }

  /** Insert: leave the list unchanged. Rerank: keep the current pair in its present order (left wins). */
  skip() {
    if (this.state.done) return;
    this.history.push(cloneState(this.state));
    if (this.state.kind === 'insert') {
      this.state.ranked = [...this.state.original];
      this.state.done = true;
      this.state.skippedItem = true;
      return;
    }
    applyChoose(this.state, 'left');
  }

  /** Keep the current position: insert at the midpoint, or keep the current pair order on a re-rank. */
  tooClose() {
    if (this.state.done) return;
    this.history.push(cloneState(this.state));
    if (this.state.kind === 'insert') {
      finishInsert(this.state, insertMid(this.state));
      this.state.comparison += 1;
      return;
    }
    applyChoose(this.state, 'left');
  }

  undo() {
    const previous = this.history.pop();
    if (previous) this.state = previous;
  }

  /** Keep the order so far. Insert uses the original list unless the item was already placed. */
  stop() {
    if (this.state.done) {
      this.state.stopped = true;
      return;
    }
    this.history.push(cloneState(this.state));
    this.state.stopped = true;
    this.state.done = true;
    if (this.state.kind === 'insert') {
      this.state.ranked = [...this.state.original];
      return;
    }
    this.state.ranked = flattenStopped(this.state);
    this.state.merge = null;
    this.state.ops = [];
    this.state.results = [];
  }
}

export function applyPairwiseActions(session: PairwiseSession, actions: readonly PairwiseAction[]): PairwiseView {
  for (const action of actions) {
    if (action.type === 'choose') session.choose(action.side);
    else if (action.type === 'skip') session.skip();
    else if (action.type === 'undo') session.undo();
    else if (action.type === 'tooClose') session.tooClose();
    else session.stop();
  }
  return session.view();
}

export function padTopTen(ranked: readonly string[], slots = 10): string[] {
  const next = filled(ranked).slice(0, slots);
  while (next.length < slots) next.push('');
  return next;
}

export function moveTopTenSlot(entries: readonly string[], from: number, to: number): string[] {
  const next = [...entries];
  if (!Number.isInteger(from) || !Number.isInteger(to) || from === to) return next;
  if (from < 0 || to < 0 || from >= next.length || to >= next.length) return next;
  const [item] = next.splice(from, 1);
  next.splice(to, 0, item);
  return next;
}

export function sameTopTenItem(a: string, b: string): boolean {
  return cleanItem(a).toLowerCase() === cleanItem(b).toLowerCase();
}
