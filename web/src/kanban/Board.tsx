import { useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { dropTargetForElements, monitorForElements } from '@atlaskit/pragmatic-drag-and-drop/adapter/element-adapter';
import { autoScrollForElements } from '@atlaskit/pragmatic-drag-and-drop-auto-scroll/element';
import { combine } from '@atlaskit/pragmatic-drag-and-drop/combine';
import { extractClosestEdge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/closest-edge/extract-closest-edge';
import { announce } from '@atlaskit/pragmatic-drag-and-drop-live-region';
import { distanceOutside, nextArmed } from '../dockRemove.ts';
import type { Note } from '../library.ts';
import { boardTargetData, isBoardTarget, isCardDrag, isCardTarget, isKanbanDrag, isLaneDrag, isLaneTarget } from './dnd.ts';
import { Glyph } from './glyphs.tsx';
import { KanbanLaneView } from './Lane.tsx';
import { addLane, boardBody, deleteLane, editCard, moveCard, moveLane, newCard, newID, parseBoard, placeCards, renameLane, sortedLanes, type BoardDoc, type Card, type Lane } from './model.ts';
import type { KanbanStore } from './store.ts';

export type BoardChange = (doc: BoardDoc) => BoardDoc;
type Menu = { kind: 'card' | 'lane'; id: string; x: number; y: number };
type Undo = { message: string; run: () => void; key: number };
type Input = { clientX: number; clientY: number };
type Target = { data: Record<string | symbol, unknown> };

const undoMs = 5_000;
const poofMs = 320;

function calm(): boolean {
  return typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function editable(target: EventTarget | null): boolean {
  return target instanceof HTMLElement && (target.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName));
}

type Props = { note: Note; store: KanbanStore; onSaveBoard: (note: Note, change: BoardChange) => Promise<unknown> };

export function KanbanBoardView({ note, store, onSaveBoard }: Props) {
  const all = useSyncExternalStore(store.subscribe, store.getSnapshot);
  const [shown, setShown] = useState<string | null>(null);
  if (shown !== null && shown === note.body) setShown(null);
  const body = shown ?? note.body;
  const doc = useMemo(() => parseBoard(body), [body]);
  const boardID = note.id.toUpperCase();
  const cards = useMemo(() => [...all.values()].filter(card => card.board.toUpperCase() === boardID), [all, boardID]);
  const lanes = useMemo(() => doc ? sortedLanes(doc) : [], [doc]);
  const placed = useMemo(() => doc ? placeCards(doc, cards) : new Map<string, Card[]>(), [doc, cards]);
  const [openCard, setOpenCard] = useState<string | null>(null);
  const [renaming, setRenaming] = useState<string | null>(null);
  const [menu, setMenu] = useState<Menu | null>(null);
  const [undo, setUndo] = useState<Undo | null>(null);
  const [armed, setArmed] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [poof, setPoof] = useState<{ x: number; y: number; key: number } | null>(null);
  const [active, setActive] = useState(0);
  const scroller = useRef<HTMLDivElement | null>(null);
  const badge = useRef<HTMLDivElement | null>(null);
  const laneNodes = useRef(new Map<string, HTMLElement>());
  const cardNodes = useRef(new Map<string, HTMLElement>());
  const armedRef = useRef(false);
  const latest = useRef({ doc, cards, placed, lanes });
  latest.current = { doc, cards, placed, lanes };

  const changeBoard = useCallback((change: BoardChange) => {
    const current = latest.current.doc;
    if (!current) return;
    const next = boardBody(change(current));
    setShown(next);
    void Promise.resolve(onSaveBoard(note, change))
      .then(() => setShown(value => value === next ? null : value))
      .catch(() => setShown(value => value === next ? null : value));
  }, [note, onSaveBoard]);

  const showUndo = (message: string, run: () => void) => setUndo({ message, run, key: Date.now() });

  const laneName = (id: string) => latest.current.lanes.find(lane => lane.id === id)?.name ?? '';
  const focusCard = (id: string) => requestAnimationFrame(() => cardNodes.current.get(id)?.focus());

  const commitMove = (id: string, lane: string, index: number, focus = false) => {
    const { doc: current, cards: all, placed: lists } = latest.current;
    if (!current) return;
    const moved = moveCard(current, all, id, lane, index, Date.now());
    if (!moved) return;
    store.change(moved);
    const size = (lists.get(lane) ?? []).filter(card => card.id !== id).length + 1;
    announce(`Moved ${moved.title} to ${laneName(lane)}, position ${Math.min(index, size - 1) + 1} of ${size}.`);
    if (focus) focusCard(id);
  };

  const removeCard = (id: string) => {
    const before = store.trash(id);
    if (!before) return;
    announce(`Removed ${before.title}.`);
    showUndo(`Removed “${before.title}”`, () => { store.restore(id); announce(`Restored ${before.title}.`); });
  };

  const removeLane = (id: string) => {
    const lane = latest.current.doc?.lanes.find(item => item.id === id);
    if (!lane) return;
    const trashed = (latest.current.placed.get(id) ?? []).map(card => card.id);
    const freshID = newID();
    changeBoard(current => deleteLane(current, id, freshID));
    store.trashLane(boardID, id);
    announce(`Removed lane ${lane.name}.`);
    showUndo(`Removed lane “${lane.name}”`, () => {
      const back: Lane = { ...lane, rev: lane.rev + 2 };
      changeBoard(current => current.lanes.some(item => item.id === id) ? current : { ...current, lanes: [...current.lanes, back] });
      for (const card of trashed) store.restore(card);
      announce(`Restored lane ${lane.name}.`);
    });
  };

  const dropCard = (id: string, targets: readonly Target[]) => {
    const inner = targets[0]?.data;
    if (!inner) return;
    const lists = latest.current.placed;
    if (isCardTarget(inner)) {
      if (inner.id === id) return;
      const others = (lists.get(inner.lane) ?? []).filter(card => card.id !== id);
      const at = others.findIndex(card => card.id === inner.id);
      if (at < 0) return;
      commitMove(id, inner.lane, extractClosestEdge(inner) === 'bottom' ? at + 1 : at);
    } else if (isLaneTarget(inner)) {
      commitMove(id, inner.lane, (lists.get(inner.lane) ?? []).filter(card => card.id !== id).length);
    }
  };

  const dropLane = (id: string, targets: readonly Target[]) => {
    const target = targets.map(item => item.data).find(isLaneTarget);
    if (!target || target.lane === id) return;
    const others = latest.current.lanes.filter(lane => lane.id !== id);
    const at = others.findIndex(lane => lane.id === target.lane);
    if (at < 0) return;
    const index = extractClosestEdge(target) === 'right' ? at + 1 : at;
    changeBoard(current => moveLane(current, id, index));
    announce(`Moved lane ${laneName(id)} to position ${index + 1} of ${others.length + 1}.`);
  };

  const handlers = useRef({ removeCard, removeLane, dropCard, dropLane });
  handlers.current = { removeCard, removeLane, dropCard, dropLane };

  const track = (input: Input) => {
    const boxes = [...laneNodes.current.values()].map(node => node.getBoundingClientRect());
    const next = nextArmed(armedRef.current, distanceOutside({ x: input.clientX, y: input.clientY }, boxes));
    if (next !== armedRef.current) {
      armedRef.current = next;
      setArmed(next);
    }
    if (badge.current) badge.current.style.transform = `translate(${input.clientX}px, ${input.clientY - 18}px)`;
  };

  useEffect(() => {
    const element = scroller.current;
    if (!element) return;
    return combine(
      dropTargetForElements({ element, canDrop: ({ source }) => isKanbanDrag(source.data), getData: () => boardTargetData() }),
      autoScrollForElements({ element, canScroll: ({ source }) => isKanbanDrag(source.data) }),
      monitorForElements({
        canMonitor: ({ source }) => isKanbanDrag(source.data),
        onDragStart: ({ location }) => {
          store.hold(true);
          setDragging(true);
          setMenu(null);
          armedRef.current = false;
          setArmed(false);
          track(location.current.input);
        },
        onDrag: ({ location }) => track(location.current.input),
        onDrop: ({ source, location }) => {
          store.hold(false);
          setDragging(false);
          track(location.current.input);
          const wasArmed = armedRef.current;
          armedRef.current = false;
          setArmed(false);
          const targets = location.current.dropTargets;
          // No target means Escape or a drop outside the board: the card goes back where it was.
          if (!targets.length) return;
          if (wasArmed && targets.some(target => isBoardTarget(target.data))) {
            if (isCardDrag(source.data)) handlers.current.removeCard(source.data.id);
            else if (isLaneDrag(source.data)) handlers.current.removeLane(source.data.id);
            if (!calm()) setPoof({ x: location.current.input.clientX, y: location.current.input.clientY, key: Date.now() });
            return;
          }
          if (isCardDrag(source.data)) handlers.current.dropCard(source.data.id, targets);
          else if (isLaneDrag(source.data)) handlers.current.dropLane(source.data.id, targets);
        },
      }),
    );
  }, [store, !!doc]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => () => store.hold(false), [store]);

  useEffect(() => {
    if (!undo) return;
    const timer = setTimeout(() => setUndo(current => current?.key === undo.key ? null : current), undoMs);
    const onKey = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() !== 'z' || !(event.metaKey || event.ctrlKey) || event.shiftKey || editable(event.target)) return;
      event.preventDefault();
      undo.run();
      setUndo(null);
    };
    window.addEventListener('keydown', onKey);
    return () => { clearTimeout(timer); window.removeEventListener('keydown', onKey); };
  }, [undo]);

  useEffect(() => {
    if (!poof) return;
    const timer = setTimeout(() => setPoof(current => current?.key === poof.key ? null : current), poofMs);
    return () => clearTimeout(timer);
  }, [poof]);

  const registerCard = useCallback((id: string, node: HTMLElement | null) => {
    if (node) cardNodes.current.set(id, node); else cardNodes.current.delete(id);
  }, []);
  const registerLane = useCallback((id: string, node: HTMLElement | null) => {
    if (node) laneNodes.current.set(id, node); else laneNodes.current.delete(id);
  }, []);

  const onScroll = () => {
    const element = scroller.current;
    if (!element) return;
    let best = 0;
    let distance = Number.POSITIVE_INFINITY;
    latest.current.lanes.forEach((lane, index) => {
      const node = laneNodes.current.get(lane.id);
      if (!node) return;
      const gap = Math.abs(node.offsetLeft - element.scrollLeft);
      if (gap < distance) { distance = gap; best = index; }
    });
    if (best !== active) setActive(best);
  };

  const showLane = (id: string) => laneNodes.current.get(id)?.scrollIntoView({ behavior: calm() ? 'auto' : 'smooth', inline: 'start', block: 'nearest' });

  if (!doc) return null;

  const addCardTo = (lane: string) => {
    const card = newCard(boardID, lane, (placed.get(lane) ?? []).at(-1)?.rank ?? null, Date.now());
    store.change(card);
    setOpenCard(card.id);
    announce(`Added a card to ${laneName(lane)}.`);
  };

  const addLaneToBoard = () => {
    const id = newID();
    changeBoard(current => addLane(current, id));
    setRenaming(id);
    requestAnimationFrame(() => showLane(id));
  };

  const menuItems = (): { label: string; run: () => void; danger?: boolean }[] => {
    if (!menu) return [];
    if (menu.kind === 'card') {
      const card = all.get(menu.id);
      if (!card) return [];
      const laneID = lanes.find(lane => (placed.get(lane.id) ?? []).some(item => item.id === card.id))?.id ?? card.lane;
      const list = placed.get(laneID) ?? [];
      const index = list.findIndex(item => item.id === card.id);
      const items: { label: string; run: () => void; danger?: boolean }[] = [{ label: 'Open', run: () => setOpenCard(card.id) }];
      if (index > 0) items.push({ label: 'Move to top', run: () => commitMove(card.id, laneID, 0, true) }, { label: 'Move up', run: () => commitMove(card.id, laneID, index - 1, true) });
      if (index >= 0 && index < list.length - 1) items.push({ label: 'Move down', run: () => commitMove(card.id, laneID, index + 1, true) });
      for (const lane of lanes) {
        if (lane.id === laneID) continue;
        items.push({ label: `Move to ${lane.name}`, run: () => commitMove(card.id, lane.id, (placed.get(lane.id) ?? []).length, true) });
      }
      items.push({ label: 'Remove', run: () => removeCard(card.id), danger: true });
      return items;
    }
    const index = lanes.findIndex(lane => lane.id === menu.id);
    if (index < 0) return [];
    const items: { label: string; run: () => void; danger?: boolean }[] = [{ label: 'Rename', run: () => setRenaming(menu.id) }];
    if (index > 0) items.push({ label: 'Move left', run: () => changeBoard(current => moveLane(current, menu.id, index - 1)) });
    if (index < lanes.length - 1) items.push({ label: 'Move right', run: () => changeBoard(current => moveLane(current, menu.id, index + 1)) });
    items.push({ label: 'Remove lane', run: () => removeLane(menu.id), danger: true });
    return items;
  };

  const problem = store.status();

  return <div className={`kanban${dragging ? ' kanban-dragging' : ''}${armed ? ' kanban-armed' : ''}`}>
    {problem && <p className="kanban-status" role="status">{problem}</p>}
    <nav className="kanban-strip" aria-label="Lanes">
      {lanes.map((lane, index) => <button key={lane.id} type="button" aria-current={index === active ? 'true' : undefined} onClick={() => showLane(lane.id)}>{lane.name}</button>)}
    </nav>
    <div ref={scroller} className="kanban-board" onScroll={onScroll}>
      {lanes.map(lane => <KanbanLaneView
        key={lane.id}
        lane={lane}
        cards={placed.get(lane.id) ?? []}
        openCard={openCard}
        editing={renaming === lane.id}
        register={registerCard}
        registerLane={registerLane}
        onOpen={setOpenCard}
        onEdit={(id, change) => {
          const card = store.card(id);
          const next = card && editCard(card, change, Date.now());
          if (next) store.change(next);
        }}
        onRemoveCard={id => { setOpenCard(null); removeCard(id); }}
        onCardMenu={(id, anchor) => setMenu({ kind: 'card', id, x: anchor.left, y: anchor.bottom + 4 })}
        onLaneMenu={(id, anchor) => setMenu({ kind: 'lane', id, x: anchor.left, y: anchor.bottom + 4 })}
        onStartRename={setRenaming}
        onRename={(id, name) => {
          setRenaming(null);
          if (name !== null) changeBoard(current => renameLane(current, id, name));
        }}
        onAddCard={addCardTo}
      />)}
      <button type="button" className="kanban-lane-add" aria-label="Add lane" onClick={addLaneToBoard}><Glyph name="plus" size={22} /></button>
    </div>
    <div ref={badge} className="kanban-remove" role="status" aria-live="polite" hidden={!armed}>Remove</div>
    {poof && <div key={poof.key} className="kanban-poof" style={{ left: poof.x, top: poof.y }} aria-hidden="true">
      {Array.from({ length: 8 }, (_, index) => <span key={index} style={{ ['--angle' as string]: `${index * 45}deg` }} />)}
    </div>}
    {menu && <KanbanMenu x={menu.x} y={menu.y} items={menuItems()} onClose={() => setMenu(null)} />}
    {undo && <div className="kanban-undo" role="status">
      <span>{undo.message}</span>
      <button type="button" onClick={() => { undo.run(); setUndo(null); }}><Glyph name="undo" size={14} />Undo</button>
      <button type="button" className="kanban-icon" aria-label="Dismiss" onClick={() => setUndo(null)}><Glyph name="close" size={14} /></button>
    </div>}
  </div>;
}

export function KanbanMenu({ x, y, items, onClose }: { x: number; y: number; items: { label: string; run: () => void; danger?: boolean }[]; onClose: () => void }) {
  const ref = useRef<HTMLDivElement | null>(null);
  useEffect(() => {
    const first = ref.current?.querySelector<HTMLButtonElement>('button');
    first?.focus();
    const close = (event: PointerEvent) => { if (!ref.current?.contains(event.target as Node)) onClose(); };
    window.addEventListener('pointerdown', close, true);
    return () => window.removeEventListener('pointerdown', close, true);
  }, [onClose]);
  const left = Math.max(8, Math.min(x, (typeof innerWidth === 'number' ? innerWidth : 1024) - 220));
  const top = Math.max(8, Math.min(y, (typeof innerHeight === 'number' ? innerHeight : 768) - 40 * items.length - 16));
  return <div
    ref={ref}
    className="kanban-menu"
    role="menu"
    style={{ left, top }}
    onKeyDown={event => {
      const buttons = [...(ref.current?.querySelectorAll<HTMLButtonElement>('button') ?? [])];
      const at = buttons.indexOf(document.activeElement as HTMLButtonElement);
      if (event.key === 'Escape') { event.preventDefault(); onClose(); }
      if (event.key === 'ArrowDown') { event.preventDefault(); buttons[(at + 1) % buttons.length]?.focus(); }
      if (event.key === 'ArrowUp') { event.preventDefault(); buttons[(at - 1 + buttons.length) % buttons.length]?.focus(); }
    }}
  >
    {items.map(item => <button key={item.label} type="button" role="menuitem" className={item.danger ? 'kanban-danger' : undefined} onClick={() => { onClose(); item.run(); }}>{item.label}</button>)}
  </div>;
}
