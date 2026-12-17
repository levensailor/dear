import { useRef, useState } from 'react';
import { motion, useMotionValue } from 'framer-motion';
import { Kanban, type BoardData, type BoardItem } from 'react-kanban-kit';
import { distanceOutside, nextArmed, type Point } from './dockRemove.ts';
import { addCard, addLane, boardBody, deleteCard, deleteLane, moveCard, moveLane, parseBoard, renameCard, renameLane, setCardText, type KanbanBoard as Board } from './kanban.ts';
import type { Note } from './library.ts';

type Editor = { id: string; kind: 'card' | 'lane'; title: string; text: string; x: number; y: number };
type Menu = { id: string; kind: 'card' | 'lane'; x: number; y: number };
type Poof = { x: number; y: number };
type Snap = { title: string; fromX: number; fromY: number; toX: number; toY: number; width: number; height: number };
type Drag = { kind: 'card' | 'lane'; id: string; title: string; dx: number; dy: number; width: number; height: number };

function boardData(name: string, board: Board): BoardData {
  const lanes = [...board.lanes].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
  const data: BoardData = {
    root: { id: 'root', title: name, parentId: null, children: lanes.map(lane => lane.id), totalChildrenCount: lanes.length },
  };
  for (const lane of lanes) {
    const cards = [...lane.cards].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
    data[lane.id] = { id: lane.id, title: lane.name, parentId: 'root', children: cards.map(card => card.id), totalChildrenCount: cards.length };
    for (const card of cards) {
      data[card.id] = {
        id: card.id,
        title: card.title,
        parentId: lane.id,
        children: [],
        totalChildrenCount: 0,
        type: 'card',
        content: { text: card.text },
      };
    }
  }
  return data;
}

function place(rect: DOMRect): { x: number; y: number } {
  return { x: Math.min(rect.left, window.innerWidth - 260), y: Math.min(rect.bottom + 8, window.innerHeight - 180) };
}

function calm(): boolean {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

function laneBoxes() {
  return [...document.querySelectorAll('.kanban-board .rkk-column-outer')].map(column => {
    const rect = column.getBoundingClientRect();
    return { left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom };
  });
}

function itemNode(kind: 'card' | 'lane', id: string): HTMLElement | null {
  const selector = kind === 'card' ? `[data-test-id="${id}"]` : `.kanban-col-${id}`;
  return document.querySelector(selector);
}

function RemoveBadge({ x, y }: { x: ReturnType<typeof useMotionValue<number>>; y: ReturnType<typeof useMotionValue<number>> }) {
  return <motion.div className="kanban-remove-anchor" style={{ x, y }}>
    <div className="kanban-remove" role="status">Remove</div>
  </motion.div>;
}

function RemovePoof({ poof }: { poof: Poof }) {
  return <div className="kanban-poof" style={{ left: poof.x, top: poof.y }} aria-hidden="true">
    {Array.from({ length: 8 }, (_, index) => {
      const angle = (index / 8) * Math.PI * 2;
      return <motion.span
        key={index}
        initial={{ x: 0, y: 0, opacity: 0.9, scale: 0.35 }}
        animate={{ x: Math.cos(angle) * 36, y: Math.sin(angle) * 28, opacity: 0, scale: 1.5 }}
        transition={{ duration: 0.3, ease: 'easeOut' }}
      />;
    })}
  </div>;
}

export function KanbanBoardView({ note, onChange }: { note: Note; onChange: (body: string) => void | Promise<unknown> }) {
  const [shown, setShown] = useState<string | null>(null);
  if (shown !== null && note.body === shown) setShown(null);
  const parsed = parseBoard(shown ?? note.body);
  const [edit, setEdit] = useState<Editor | null>(null);
  const [armed, setArmed] = useState(false);
  const [menu, setMenu] = useState<Menu | null>(null);
  const [poof, setPoof] = useState<Poof | null>(null);
  const [snap, setSnap] = useState<Snap | null>(null);
  const dragged = useRef(false);
  const drag = useRef<Drag | null>(null);
  const armedRef = useRef(false);
  const skipMove = useRef(false);
  const boardRef = useRef<Board | null>(parsed?.board ?? null);
  const nameRef = useRef(parsed?.name ?? '');
  const badgeX = useMotionValue(0);
  const badgeY = useMotionValue(0);
  if (!parsed) return null;
  const { name, board } = parsed;
  const reveal = (text: string) => {
    setShown(text);
    void Promise.resolve(onChange(text)).catch(() => setShown(current => current === text ? null : current));
  };
  boardRef.current = board;
  nameRef.current = name;
  const commit = (next: Board) => reveal(boardBody(name, next));
  const saveEdit = (next: Editor) => {
    const current = boardRef.current;
    const title = nameRef.current;
    if (!current) return;
    const updated = next.kind === 'lane'
      ? renameLane(current, next.id, next.title)
      : setCardText(renameCard(current, next.id, next.title), next.id, next.text);
    reveal(boardBody(title, updated));
    setEdit(null);
  };
  const trackBadge = (point: Point, item: Drag) => {
    badgeX.set(point.x + item.dx + item.width / 2);
    badgeY.set(point.y + item.dy - 12);
  };
  const springHome = (item: Drag, point: Point) => {
    if (calm()) return;
    const fromX = point.x + item.dx;
    const fromY = point.y + item.dy;
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        const node = itemNode(item.kind, item.id);
        const home = node?.getBoundingClientRect();
        if (!node || !home || home.width === 0) return;
        node.classList.add('kanban-settling');
        setSnap({ title: item.title, fromX, fromY, toX: home.left, toY: home.top, width: home.width, height: home.height });
      });
    });
  };
  const arm = (kind: 'card' | 'lane', id: string, title: string) => {
    if (drag.current?.id === id) return;
    const node = itemNode(kind, id);
    const rect = node?.getBoundingClientRect();
    const origin = { x: rect?.left ?? 0, y: rect?.top ?? 0 };
    drag.current = { kind, id, title: title || (kind === 'lane' ? 'Lane' : 'task'), dx: 0, dy: 0, width: rect?.width ?? 180, height: rect?.height ?? 36 };
    dragged.current = true;
    skipMove.current = false;
    armedRef.current = false;
    setArmed(false);
    const point = { x: origin.x, y: origin.y };
    let moved = false;
    let finished = false;
    let grabbed = false;
    const follow = (event: { clientX: number; clientY: number }) => {
      const item = drag.current;
      if (!item || (event.clientX === 0 && event.clientY === 0)) return;
      moved = true;
      point.x = event.clientX;
      point.y = event.clientY;
      if (!grabbed && rect && (event.clientX !== 0 || event.clientY !== 0)) {
        grabbed = true;
        item.dx = origin.x - event.clientX;
        item.dy = origin.y - event.clientY;
      }
      const distance = distanceOutside(point, laneBoxes());
      const next = skipMove.current ? false : nextArmed(armedRef.current, distance);
      if (next !== armedRef.current) {
        armedRef.current = next;
        setArmed(next);
      }
      trackBadge(point, item);
    };
    const finish = () => {
      if (finished) return;
      finished = true;
      window.removeEventListener('pointermove', follow);
      window.removeEventListener('dragover', follow);
      window.removeEventListener('keydown', onKey);
      const item = drag.current;
      drag.current = null;
      const wasArmed = armedRef.current;
      armedRef.current = false;
      setArmed(false);
      const current = boardRef.current;
      const boardName = nameRef.current;
      if (!moved || !item || !current) return;
      const inside = distanceOutside(point, laneBoxes()) === 0;
      if (skipMove.current || !wasArmed) {
        if (skipMove.current || !inside) springHome(item, point);
        return;
      }
      if (!calm()) {
        setPoof({ x: point.x, y: point.y });
        window.setTimeout(() => setPoof(current => current && current.x === point.x && current.y === point.y ? null : current), 320);
      }
      const next = item.kind === 'lane' ? deleteLane(current, item.id) : deleteCard(current, item.id);
      reveal(boardBody(boardName, next));
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== 'Escape' || !drag.current) return;
      event.preventDefault();
      skipMove.current = true;
      armedRef.current = false;
      setArmed(false);
    };
    window.addEventListener('pointermove', follow);
    window.addEventListener('dragover', follow);
    window.addEventListener('pointerup', finish, { once: true });
    window.addEventListener('dragend', finish, { once: true });
    window.addEventListener('keydown', onKey);
  };
  const openMenu = (event: { preventDefault: () => void; clientX: number; clientY: number }, kind: 'card' | 'lane', id: string) => {
    event.preventDefault();
    dragged.current = true;
    setMenu({ kind, id, x: event.clientX, y: event.clientY });
  };
  const removeFromMenu = () => {
    const current = boardRef.current;
    if (!menu || !current) return;
    const next = menu.kind === 'lane' ? deleteLane(current, menu.id) : deleteCard(current, menu.id);
    reveal(boardBody(nameRef.current, next));
    setMenu(null);
  };
  return <>
    <Kanban
      dataSource={boardData(name, board)}
      configMap={{
        card: {
          isDraggable: true,
          render: ({ data }: { data: BoardItem }) => <article
            className="kanban-card"
            onContextMenu={event => openMenu(event, 'card', data.id)}
          >
            <span className="kanban-card-title">{data.title}</span>
          </article>,
        },
      }}
      virtualization={false}
      allowColumnDrag
      allowColumnAdder
      allowListFooter={() => true}
      rootClassName={armed ? 'kanban-board kanban-remove-armed' : 'kanban-board'}
      rootStyle={{ height: '100%', minHeight: 0 }}
      cardsGap={16}
      columnWrapperClassName={column => `kanban-col-${column.id}`}
      columnStyle={() => ({ background: 'color-mix(in srgb, var(--dear-text) 4%, var(--dear-background))', border: '1px solid var(--line)' })}
      columnHeaderStyle={() => ({ height: 'auto', minHeight: 28, background: 'transparent' })}
      cardWrapperStyle={() => ({ background: 'var(--dear-background)', border: '1px solid var(--line)', borderRadius: 8 })}
      renderColumnHeader={column => <header className="kanban-lane-name">
        <button type="button" onContextMenu={event => openMenu(event, 'lane', column.id)} onClick={event => {
          if (dragged.current) { dragged.current = false; return; }
          const rect = event.currentTarget.getBoundingClientRect();
          setEdit({ id: column.id, kind: 'lane', title: column.title, text: '', ...place(rect) });
        }}>{column.title}</button>
      </header>}
      renderListFooter={column => <button type="button" className="kanban-add" aria-label="Add card" onClick={() => commit(addCard(board, column.id))}>+</button>}
      renderColumnAdder={() => <button type="button" className="kanban-lane-add" aria-label="Add lane" onClick={() => commit(addLane(board))}>+</button>}
      onCardMove={move => {
        if (skipMove.current) return;
        commit(moveCard(board, move.cardId, move.toColumnId, move.position));
      }}
      onColumnMove={move => {
        if (skipMove.current) return;
        commit(moveLane(board, move.columnId, move.toIndex));
      }}
      onCardDndStateChange={info => {
        if ((info.state.type === 'is-dragging' || info.state.type === 'is-dragging-and-left-self' || info.state.type === 'preview') && info.card) arm('card', info.card.id, info.card.title);
      }}
      onColumnDndStateChange={info => {
        if ((info.state.type === 'is-dragging' || info.state.type === 'is-dragging-and-left-self' || info.state.type === 'preview') && info.column) arm('lane', info.column.id, info.column.title);
      }}
      onCardClick={(event, card) => {
        if (dragged.current) { dragged.current = false; return; }
        const rect = event.currentTarget.getBoundingClientRect();
        setEdit({ id: card.id, kind: 'card', title: card.title, text: String(card.content?.text ?? ''), ...place(rect) });
      }}
    />
    {armed && <RemoveBadge x={badgeX} y={badgeY} />}
    {poof && <RemovePoof poof={poof} />}
    {snap && <motion.div
      className="kanban-snap"
      style={{ width: snap.width, height: snap.height }}
      initial={{ x: snap.fromX, y: snap.fromY }}
      animate={{ x: snap.toX, y: snap.toY }}
      transition={{ type: 'spring', stiffness: 400, damping: 28 }}
      onAnimationComplete={() => {
        document.querySelector('.kanban-settling')?.classList.remove('kanban-settling');
        setSnap(null);
      }}
    >{snap.title}</motion.div>}
    {edit && <form className="kanban-pop" style={{ left: edit.x, top: edit.y }} onSubmit={event => { event.preventDefault(); saveEdit(edit); }} onPointerDown={event => event.stopPropagation()}>
      <input aria-label={edit.kind === 'lane' ? 'Lane name' : 'Card name'} value={edit.title} autoFocus onChange={event => setEdit({ ...edit, title: event.target.value })} onKeyDown={event => { if (event.key === 'Escape') setEdit(null); }} />
      {edit.kind === 'card' && <textarea aria-label="Card details" rows={3} value={edit.text} onChange={event => setEdit({ ...edit, text: event.target.value })} />}
      <button type="submit" className="btn-primary-soft">Done</button>
    </form>}
    {menu && <div className="kanban-menu" style={{ left: menu.x, top: menu.y }} role="menu">
      <button type="button" role="menuitem" onClick={removeFromMenu}>Remove</button>
    </div>}
    {(edit || menu) && <button type="button" className="kanban-pop-scrim" aria-label="Close editor" onClick={() => { if (edit) saveEdit(edit); setMenu(null); }} />}
  </>;
}
